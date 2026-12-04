// std/os/x11.asm — Layer 2: Zero-Dependency Native X11 Wire-Protocol Client (x86-64 & AArch64)
// Dependencies: Layer 0 (abi/linux, abi/wayland, abi/x11), Layer 1 (mem), Layer 2 (os/linux text+ipc).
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
    app_id_ptr:              u64            // +56  optional cstr WM_CLASS (set via x11_set_app_id before open; default "kyogre")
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
// x86-64 Implementation (SysV AMD64)
// ============================================================================
if_arch x86_64
bits 64

contract x11_env_lookup
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract x11_set_app_id
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_set_config
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_fd
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_state
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_has_blur
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_next_event
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract _x11_push_ev
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract _x11_dispatch_ev
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract x11_read_exact
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract x11_intern_atom
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract x11_load_xauth
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4480
    stack_net 0
end

contract _x11_handshake
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 12928
    stack_net 0
end

contract x11_open_fd
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 13056
    stack_net 0
end

contract x11_open
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 13248
    stack_net 0
end

contract x11_poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract x11_pump
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract x11_op
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract x11_present_xrgb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract x11_present_argb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract x11_present_rgba32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract x11_resize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract x11_get_keyboard_mapping
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
    stack_net 0
end

region text, align=16

// x11_env_lookup(rdi=char** envp, rsi=key_with_eq_cstr) -> rax=val_cstr or 0
x11_env_lookup:
    test rdi, rdi
    jz .nf
    test rsi, rsi
    jz .nf
.elp:
    mov r8, [rdi]
    test r8, r8
    jz .nf
    mov r9, rsi
    mov rdx, r8
.clp:
    mov al, [r9]
    test al, al
    jz .hit
    mov cl, [rdx]
    cmp al, cl
    jne .nx
    add r9, 1
    add rdx, 1
    jmp .clp
.hit:
    mov rax, rdx
    ret
.nx:
    add rdi, 8
    jmp .elp
.nf:
    xor eax, eax
    ret

// x11_set_app_id(rdi=X11Window*, rsi=app_id_cstr)
x11_set_app_id:
    test rdi, rdi
    jz .done
    mov [rdi + X11Window.app_id_ptr], rsi
.done:
    ret

// x11_set_config(rdi=X11Window*, esi=cfg_flags)
x11_set_config:
    test rdi, rdi
    jz .done
    mov [rdi + X11Window.cfg_flags], esi
.done:
    ret

// x11_fd(rdi=X11Window*) -> eax=fd or -1
x11_fd:
    test rdi, rdi
    jz .none
    mov eax, [rdi + X11Window.fd]
    ret
.none:
    mov eax, -1
    ret

// x11_state(rdi=X11Window*) -> eax=wl.WIN_STATE_* bitmask
x11_state:
    test rdi, rdi
    jz .zero
    mov eax, [rdi + X11Window.win_state]
    ret
.zero:
    xor eax, eax
    ret

// x11_has_blur(rdi=X11Window*) -> rax=1 if _KDE_NET_WM_BLUR_BEHIND_REGION atom interned, else 0
x11_has_blur:
    xor eax, eax
    test rdi, rdi
    jz .done
    cmp dword [rdi + X11Window.atom_kde_blur], 0
    je .done
    mov eax, 1
.done:
    ret

// x11_next_event(rdi=X11Window*, rsi=wl.InputEvent*) -> rax=1 popped / 0 empty
x11_next_event:
    test rdi, rdi
    jz .empty
    test rsi, rsi
    jz .empty
    mov eax, [rdi + X11Window.ev_count]
    test eax, eax
    jz .empty
    mov ecx, [rdi + X11Window.ev_head]
    lea edx, [ecx + ecx * 2]
    shl edx, 3                      // ev_head * 24
    lea r8, [rdi + X11Window.ev_fifo]
    add r8, rdx
    mov rdx, [r8 + 0]
    mov [rsi + 0], rdx
    mov rdx, [r8 + 8]
    mov [rsi + 8], rdx
    mov rdx, [r8 + 16]
    mov [rsi + 16], rdx
    add ecx, 1
    and ecx, wl.WIN_EV_FIFO_MASK
    mov [rdi + X11Window.ev_head], ecx
    sub eax, 1
    mov [rdi + X11Window.ev_count], eax
    mov eax, 1
    ret
.empty:
    xor eax, eax
    ret

// _x11_push_ev(rdi=X11Window*, esi=type, edx=code, ecx=val, r8d=aux, r9=(time<<32)|mods)
_x11_push_ev:
    mov eax, [rdi + X11Window.ev_count]
    cmp eax, wl.WIN_EV_FIFO_CAP
    jb .has_room
    // Ring full: drop oldest
    mov r10d, [rdi + X11Window.ev_head]
    add r10d, 1
    and r10d, wl.WIN_EV_FIFO_MASK
    mov [rdi + X11Window.ev_head], r10d
    mov eax, wl.WIN_EV_FIFO_CAP - 1
.has_room:
    mov r10d, [rdi + X11Window.ev_tail]
    lea r11d, [r10d + r10d * 2]
    shl r11d, 3                     // ev_tail * 24
    add r11, rdi
    mov [r11 + X11Window.ev_fifo + 0], esi
    mov [r11 + X11Window.ev_fifo + 4], edx
    mov [r11 + X11Window.ev_fifo + 8], ecx
    mov [r11 + X11Window.ev_fifo + 12], r8d
    mov [r11 + X11Window.ev_fifo + 16], r9
    add r10d, 1
    and r10d, wl.WIN_EV_FIFO_MASK
    mov [rdi + X11Window.ev_tail], r10d
    add eax, 1
    mov [rdi + X11Window.ev_count], eax
    ret

// _x11_dispatch_ev(rdi=X11Window*, rsi=u8* ev32)
// Updates LinuxInput (if non-NULL), win_state, last_root_x/y/btn, and pushes InputEvent into FIFO.
_x11_dispatch_ev:
    frame save rbx, r12, align 16
        mov rbx, rdi                // X11Window*
        mov r12, rsi                // ev32*
        movzx eax, byte [r12 + 0]
        and eax, 0x7f
        cmp eax, x11p.X11_EVENT_KEY_PRESS
        je .ev_kdown
        cmp eax, x11p.X11_EVENT_KEY_RELEASE
        je .ev_kup
        cmp eax, x11p.X11_EVENT_BUTTON_PRESS
        je .ev_bdown
        cmp eax, x11p.X11_EVENT_BUTTON_RELEASE
        je .ev_bup
        cmp eax, x11p.X11_EVENT_MOTION_NOTIFY
        je .ev_motion
        cmp eax, x11p.X11_EVENT_ENTER_NOTIFY
        je .ev_enter
        cmp eax, x11p.X11_EVENT_LEAVE_NOTIFY
        je .ev_leave
        cmp eax, x11p.X11_EVENT_FOCUS_IN
        je .ev_fin
        cmp eax, x11p.X11_EVENT_FOCUS_OUT
        je .ev_fout
        cmp eax, x11p.X11_EVENT_EXPOSE
        je .ev_expose
        cmp eax, x11p.X11_EVENT_CONFIGURE
        je .ev_cfg
        cmp eax, x11p.X11_EVENT_CLIENT_MESSAGE
        je .ev_cmsg
        cmp eax, x11p.X11_EVENT_MAPPING_NOTIFY
        je .ev_map
        jmp .done

    .ev_kdown:
        movzx edx, byte [r12 + 1]
        sub edx, x11p.X11_EVDEV_KEYCODE_OFFSET
        and edx, 0xff
        movzx eax, word [r12 + 28]  // state (mods)
        mov [rbx + X11Window.last_mods], eax
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .kd_fifo
        or byte [r8 + wl.LinuxInput.key_down + rdx], 3
        cmp edx, wl.LINUX_KEY_ESC
        jne .kd_fifo
        test dword [rbx + X11Window.cfg_flags], wl.WIN_CFG_NO_ESC_QUIT
        jnz .kd_fifo
        mov dword [r8 + wl.LinuxInput.quit_req], 1
    .kd_fifo:
        mov r9d, [r12 + 4]          // time
        shl r9, 32
        or r9, rax                  // (time<<32)|mods
        mov rdi, rbx
        mov esi, wl.WIN_EV_KEY
        mov ecx, 1                  // press
        xor r8d, r8d
        call _x11_push_ev
        jmp .done

    .ev_kup:
        movzx edx, byte [r12 + 1]
        sub edx, x11p.X11_EVDEV_KEYCODE_OFFSET
        and edx, 0xff
        movzx eax, word [r12 + 28]
        mov [rbx + X11Window.last_mods], eax
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .ku_fifo
        and byte [r8 + wl.LinuxInput.key_down + rdx], 2
    .ku_fifo:
        mov r9d, [r12 + 4]
        shl r9, 32
        or r9, rax
        mov rdi, rbx
        mov esi, wl.WIN_EV_KEY
        xor ecx, ecx                // release
        xor r8d, r8d
        call _x11_push_ev
        jmp .done

    .ev_bdown:
        movzx ecx, byte [r12 + 1]   // X11 button 1..7
        movzx eax, word [r12 + 28]  // mods
        mov r9d, [r12 + 4]          // time
        shl r9, 32
        or r9, rax
        // Wheel buttons 4/5/6/7 -> WIN_EV_SCROLL on press ONLY
        cmp ecx, 4
        je .scr_up
        cmp ecx, 5
        je .scr_dn
        cmp ecx, 6
        je .scr_lt
        cmp ecx, 7
        je .scr_rt
        // Save root_x, root_y, button for _NET_WM_MOVERESIZE
        movsx eax, word [r12 + 20]
        mov [rbx + X11Window.last_root_x], eax
        movsx eax, word [r12 + 22]
        mov [rbx + X11Window.last_root_y], eax
        mov [rbx + X11Window.last_btn], ecx
        // Map X11 button 1->1, 2->4, 3->2, else raw
        mov edx, 1
        cmp ecx, 1
        je .bd_map
        mov edx, 4
        cmp ecx, 2
        je .bd_map
        mov edx, 2
        cmp ecx, 3
        je .bd_map
        mov edx, ecx
        jmp .bd_fifo
    .bd_map:
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .bd_fifo
        or [r8 + wl.LinuxInput.mouse_buttons], edx
        mov eax, edx
        shl eax, 8
        or [r8 + wl.LinuxInput.mouse_buttons], eax
    .bd_fifo:
        mov rdi, rbx
        mov esi, wl.WIN_EV_BUTTON
        mov ecx, 1
        xor r8d, r8d
        call _x11_push_ev
        jmp .done

    .scr_up:
        xor edx, edx
        mov ecx, -256
        jmp .scr_push
    .scr_dn:
        xor edx, edx
        mov ecx, 256
        jmp .scr_push
    .scr_lt:
        mov edx, wl.WL_POINTER_AXIS_HORIZONTAL
        mov ecx, -256
        jmp .scr_push
    .scr_rt:
        mov edx, wl.WL_POINTER_AXIS_HORIZONTAL
        mov ecx, 256
    .scr_push:
        mov rdi, rbx
        mov esi, wl.WIN_EV_SCROLL
        xor r8d, r8d
        call _x11_push_ev
        jmp .done

    .ev_bup:
        movzx ecx, byte [r12 + 1]
        // Ignore wheel button releases (4..7)
        cmp ecx, 4
        jb .bu_norm
        cmp ecx, 7
        jbe .done
    .bu_norm:
        movzx eax, word [r12 + 28]
        mov r9d, [r12 + 4]
        shl r9, 32
        or r9, rax
        mov edx, 1
        cmp ecx, 1
        je .bu_map
        mov edx, 4
        cmp ecx, 2
        je .bu_map
        mov edx, 2
        cmp ecx, 3
        je .bu_map
        mov edx, ecx
        jmp .bu_fifo
    .bu_map:
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .bu_fifo
        mov eax, edx
        not eax
        and [r8 + wl.LinuxInput.mouse_buttons], eax
    .bu_fifo:
        mov rdi, rbx
        mov esi, wl.WIN_EV_BUTTON
        xor ecx, ecx
        xor r8d, r8d
        call _x11_push_ev
        jmp .done

    .ev_motion:
        movsx eax, word [r12 + 20]
        mov [rbx + X11Window.last_root_x], eax
        movsx eax, word [r12 + 22]
        mov [rbx + X11Window.last_root_y], eax
        movsx ecx, word [r12 + 24]  // event_x
        movsx r8d, word [r12 + 26]  // event_y
        mov rax, [rbx + X11Window.input_ptr]
        test rax, rax
        jz .mo_fifo
        mov [rax + wl.LinuxInput.mouse_x], ecx
        mov [rax + wl.LinuxInput.mouse_y], r8d
    .mo_fifo:
        movzx eax, word [r12 + 28]
        mov r9d, [r12 + 4]
        shl r9, 32
        or r9, rax
        mov rdi, rbx
        mov esi, wl.WIN_EV_MOTION
        xor edx, edx
        call _x11_push_ev
        jmp .done

    .ev_enter:
        movsx ecx, word [r12 + 24]
        movsx r8d, word [r12 + 26]
        movzx eax, word [r12 + 28]
        mov r9d, [r12 + 4]
        shl r9, 32
        or r9, rax
        mov rdi, rbx
        mov esi, wl.WIN_EV_ENTER
        xor edx, edx
        call _x11_push_ev
        jmp .done

    .ev_leave:
        movzx eax, word [r12 + 28]
        mov r9d, [r12 + 4]
        shl r9, 32
        or r9, rax
        mov rdi, rbx
        mov esi, wl.WIN_EV_LEAVE
        xor edx, edx
        xor ecx, ecx
        xor r8d, r8d
        call _x11_push_ev
        jmp .done

    .ev_fin:
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_FOCUSED | wl.WIN_STATE_ACTIVATED
        mov rdi, rbx
        mov esi, wl.WIN_EV_FOCUS
        xor edx, edx
        mov ecx, 1
        xor r8d, r8d
        xor r9d, r9d
        call _x11_push_ev
        jmp .done

    .ev_fout:
        and dword [rbx + X11Window.win_state], 0xffffffff ^ (wl.WIN_STATE_FOCUSED | wl.WIN_STATE_ACTIVATED)
        mov rdi, rbx
        mov esi, wl.WIN_EV_FOCUS
        xor edx, edx
        xor ecx, ecx
        xor r8d, r8d
        xor r9d, r9d
        call _x11_push_ev
        jmp .done

    .ev_expose:
        movzx ecx, word [r12 + 12]
        movzx r8d, word [r12 + 14]
        mov rdi, rbx
        mov esi, wl.WIN_EV_EXPOSE
        xor edx, edx
        xor r9d, r9d
        call _x11_push_ev
        jmp .done

    .ev_cfg:
        movzx ecx, word [r12 + 20]
        movzx r8d, word [r12 + 22]
        test ecx, ecx
        jz .done
        test r8d, r8d
        jz .done
        mov rax, [rbx + X11Window.input_ptr]
        test rax, rax
        jz .cfg_fifo
        mov [rax + wl.LinuxInput.client_w], ecx
        mov [rax + wl.LinuxInput.client_h], r8d
        mov dword [rax + wl.LinuxInput.resized], 1
    .cfg_fifo:
        mov rdi, rbx
        mov esi, wl.WIN_EV_CONFIGURE
        mov edx, [rbx + X11Window.win_state]
        xor r9d, r9d
        call _x11_push_ev
        jmp .done

    .ev_cmsg:
        mov eax, [rbx + X11Window.wm_delete]
        test eax, eax
        jz .done
        cmp [r12 + 12], eax
        jne .done
        mov rax, [rbx + X11Window.input_ptr]
        test rax, rax
        jz .cm_fifo
        mov dword [rax + wl.LinuxInput.quit_req], 1
    .cm_fifo:
        mov rdi, rbx
        mov esi, wl.WIN_EV_CLOSE
        xor edx, edx
        xor ecx, ecx
        xor r8d, r8d
        xor r9d, r9d
        call _x11_push_ev
        jmp .done

    .ev_map:
        movzx edx, byte [r12 + 4]   // request
        movzx ecx, byte [r12 + 5]   // first_keycode
        movzx r8d, byte [r12 + 6]   // count
        mov rdi, rbx
        mov esi, wl.WIN_EV_KEYMAP
        xor r9d, r9d
        call _x11_push_ev

    .done:
    end
    ret

// x11_read_exact(edi=fd, rsi=buf, rdx=len) -> rax=0 ok / -err
x11_read_exact:
    frame save rbx, r12, r13, align 16
        mov ebx, edi
        mov r12, rsi
        mov r13, rdx
    .lp:
        test r13, r13
        jz .ok
        mov edi, ebx
        mov rsi, r12
        mov rdx, r13
        call linux.read
        test rax, rax
        jg .adv
        jz .eof
        cmp rax, -sys.EINTR
        je .lp
        jmp .done
    .adv:
        add r12, rax
        sub r13, rax
        jmp .lp
    .eof:
        mov rax, -sys.EPIPE
        jmp .done
    .ok:
        xor eax, eax
    .done:
    end
    ret

// x11_intern_atom(edi=fd, rsi=name_cstr, edx=name_len) -> rax=atom_id (0 on error)
x11_intern_atom:
    frame save rbx, r12, locals(tx: u8[80], rx: u8[32]), align 16
        mov ebx, edi
        mov r12d, edx
        cmp r12d, 64
        ja .zero

        lea eax, [r12d + 3]
        and eax, -4
        lea ecx, [eax + 8]
        mov edx, ecx
        shr edx, 2
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_INTERN_ATOM
        mov byte [rsp + frame.tx + 1], 0
        mov [rsp + frame.tx + 2], dx
        mov [rsp + frame.tx + 4], r12w
        mov word [rsp + frame.tx + 6], 0

        xor r8d, r8d
    .cp:
        cmp r8d, r12d
        jae .pad
        mov r9b, [rsi + r8]
        mov [rsp + frame.tx + 8 + r8], r9b
        add r8d, 1
        jmp .cp
    .pad:
        cmp r8d, eax
        jae .send
        mov byte [rsp + frame.tx + 8 + r8], 0
        add r8d, 1
        jmp .pad
    .send:
        mov edi, ebx
        lea rsi, [rsp + frame.tx]
        mov edx, ecx
        call linux.write_all
        test rax, rax
        jl .zero

    .rd_lp:
        mov edi, ebx
        lea rsi, [rsp + frame.rx]
        mov edx, 32
        call x11_read_exact
        test rax, rax
        jnz .zero
        movzx eax, byte [rsp + frame.rx + 0]
        cmp eax, 1
        je .got_reply
        test eax, eax
        jz .zero
        jmp .rd_lp
    .got_reply:
        mov eax, [rsp + frame.rx + 8]
        jmp .done
    .zero:
        xor eax, eax
    .done:
    end
    ret

// x11_load_xauth(rdi=envp, rsi=disp_num_cstr, rdx=disp_num_len, rcx=out_cookie16) -> rax=16 if found / 0 if none
// Streams through arbitrary-size .Xauthority files (> 4 KiB!) via a 4 KiB sliding window.
x11_load_xauth:
    frame save rbx, r12, r13, r14, r15, locals(path: u8[256], buf: u8[4096], disp_ptr: u64, disp_len: u32, fd: i32, num_ok: u32, name_ok: u32, need: u32, skip: u32, stage: u32), align 16
        mov r12, rdi                // envp
        mov [rsp + frame.disp_ptr], rsi
        mov [rsp + frame.disp_len], edx
        mov r14, rcx                // out_cookie16
        mov dword [rsp + frame.fd], -1

        // Try $XAUTHORITY first, else $HOME/.Xauthority
        mov rdi, r12
        lea rsi, [rel .s_env_xauth]
        call x11_env_lookup
        test rax, rax
        jnz .open_path

        mov rdi, r12
        lea rsi, [rel .s_env_home]
        call x11_env_lookup
        test rax, rax
        jz .none
        lea r8, [rsp + frame.path]
        xor ecx, ecx
    .cp_home:
        mov dl, [rax + rcx]
        test dl, dl
        jz .add_xa
        cmp ecx, 230
        jae .none
        mov [r8 + rcx], dl
        add ecx, 1
        jmp .cp_home
    .add_xa:
        lea rsi, [rel .s_dot_xauth]
        xor edx, edx
    .cp_xa:
        mov r9b, [rsi + rdx]
        mov [r8 + rcx], r9b
        add ecx, 1
        add edx, 1
        test r9b, r9b
        jnz .cp_xa
        lea rax, [rsp + frame.path]

    .open_path:
        mov edi, sys.AT_FDCWD
        mov rsi, rax
        mov edx, sys.O_RDONLY | sys.O_CLOEXEC
        xor ecx, ecx
        call linux.openat
        test rax, rax
        jl .none
        mov [rsp + frame.fd], eax

        // Streaming state: r12d = pos, r13d = avail (0 <= pos <= avail <= 4096), r15 = &buf[0]
        xor r12d, r12d
        xor r13d, r13d
        lea r15, [rsp + frame.buf]

        // State machine stages for streaming each record:
        // stage 0: need 4B (family + alen) -> skip alen -> stage 1
        // stage 1: need 2B (nlen) -> check/skip num -> stage 2
        // stage 2: need 2B (mlen) -> check/skip name -> stage 3
        // stage 3: need 2B (dlen) -> check/skip data -> stage 0
        // stage 4: check num (need = disp_len)
        // stage 5: check name (need = 18)
        // stage 6: copy cookie (need = 16)
    .st0:
        mov dword [rsp + frame.stage], 0
        mov dword [rsp + frame.need], 4
        jmp .ensure

    .do_st0:
        movzx eax, byte [r15 + r12 + 2]
        shl eax, 8
        movzx ecx, byte [r15 + r12 + 3]
        or eax, ecx                 // alen
        add r12d, 4
        mov [rsp + frame.skip], eax
        mov dword [rsp + frame.stage], 1
        jmp .do_skip

    .st1:
        mov dword [rsp + frame.stage], 1
        mov dword [rsp + frame.need], 2
        jmp .ensure

    .do_st1:
        movzx eax, byte [r15 + r12 + 0]
        shl eax, 8
        movzx ecx, byte [r15 + r12 + 1]
        or eax, ecx                 // nlen
        add r12d, 2
        test eax, eax
        jz .n_wild
        cmp eax, [rsp + frame.disp_len]
        jne .n_skip
        cmp eax, 16
        ja .n_skip
        mov [rsp + frame.need], eax
        mov dword [rsp + frame.stage], 4
        jmp .ensure
    .n_wild:
        mov dword [rsp + frame.num_ok], 1
        jmp .st2
    .n_skip:
        mov dword [rsp + frame.num_ok], 0
        mov [rsp + frame.skip], eax
        mov dword [rsp + frame.stage], 2
        jmp .do_skip

    .do_st4:
        lea rdi, [r15 + r12]
        mov rsi, [rsp + frame.disp_ptr]
        mov edx, [rsp + frame.need]
        call mem.eq
        mov [rsp + frame.num_ok], eax
        add r12d, [rsp + frame.need]

    .st2:
        mov dword [rsp + frame.stage], 2
        mov dword [rsp + frame.need], 2
        jmp .ensure

    .do_st2:
        movzx eax, byte [r15 + r12 + 0]
        shl eax, 8
        movzx ecx, byte [r15 + r12 + 1]
        or eax, ecx                 // mlen
        add r12d, 2
        cmp dword [rsp + frame.num_ok], 0
        je .m_skip
        cmp eax, 18
        jne .m_skip
        mov dword [rsp + frame.need], 18
        mov dword [rsp + frame.stage], 5
        jmp .ensure
    .m_skip:
        mov dword [rsp + frame.name_ok], 0
        mov [rsp + frame.skip], eax
        mov dword [rsp + frame.stage], 3
        jmp .do_skip

    .do_st5:
        lea rdi, [r15 + r12]
        lea rsi, [rel x11_s_mit]
        mov edx, 18
        call mem.eq
        mov [rsp + frame.name_ok], eax
        add r12d, 18

    .st3:
        mov dword [rsp + frame.stage], 3
        mov dword [rsp + frame.need], 2
        jmp .ensure

    .do_st3:
        movzx eax, byte [r15 + r12 + 0]
        shl eax, 8
        movzx ecx, byte [r15 + r12 + 1]
        or eax, ecx                 // dlen
        add r12d, 2
        cmp dword [rsp + frame.name_ok], 0
        je .d_skip
        cmp eax, 16
        jne .d_skip
        mov dword [rsp + frame.need], 16
        mov dword [rsp + frame.stage], 6
        jmp .ensure
    .d_skip:
        mov [rsp + frame.skip], eax
        mov dword [rsp + frame.stage], 0
        jmp .do_skip

    .do_st6:
        mov rax, [r15 + r12 + 0]
        mov [r14 + 0], rax
        mov rax, [r15 + r12 + 8]
        mov [r14 + 8], rax
        mov edi, [rsp + frame.fd]
        call linux.close
        mov eax, 16
        jmp .done

    // Ensure [rsp + frame.need] bytes are available at r15 + r12
    .ensure:
        mov eax, r13d
        sub eax, r12d
        cmp eax, [rsp + frame.need]
        jae .dispatch_stage
        // Compact remaining bytes to buf[0]
        xor ecx, ecx
    .comp_lp:
        cmp ecx, eax
        jae .comp_done
        lea edx, [r12d + ecx]
        mov bl, [r15 + rdx]
        mov [r15 + rcx], bl
        add ecx, 1
        jmp .comp_lp
    .comp_done:
        xor r12d, r12d
        mov r13d, eax
    .refill_lp:
        cmp r13d, [rsp + frame.need]
        jae .dispatch_stage
        mov edi, [rsp + frame.fd]
        lea rsi, [r15 + r13]
        mov edx, 4096
        sub edx, r13d
        call linux.read
        test rax, rax
        jg .refill_add
        jz .close_none
        cmp rax, -sys.EINTR
        je .refill_lp
        jmp .close_none
    .refill_add:
        add r13d, eax
        jmp .refill_lp

    // Skip [rsp + frame.skip] bytes across buffer boundaries
    .do_skip:
        mov ebx, [rsp + frame.skip]
    .skip_lp:
        test ebx, ebx
        jz .skip_done
        mov eax, r13d
        sub eax, r12d
        test eax, eax
        jz .skip_refill
        cmp eax, ebx
        jbe .skip_take
        mov eax, ebx
    .skip_take:
        add r12d, eax
        sub ebx, eax
        jmp .skip_lp
    .skip_refill:
        xor r12d, r12d
        xor r13d, r13d
        mov edi, [rsp + frame.fd]
        mov rsi, r15
        mov edx, 4096
        call linux.read
        test rax, rax
        jg .skip_got
        jz .close_none
        cmp rax, -sys.EINTR
        je .skip_refill
        jmp .close_none
    .skip_got:
        mov r13d, eax
        jmp .skip_lp
    .skip_done:
        mov eax, [rsp + frame.stage]
        test eax, eax
        jz .st0
        cmp eax, 1
        je .st1
        cmp eax, 2
        je .st2
        jmp .st3

    .dispatch_stage:
        mov eax, [rsp + frame.stage]
        test eax, eax
        jz .do_st0
        cmp eax, 1
        je .do_st1
        cmp eax, 2
        je .do_st2
        cmp eax, 3
        je .do_st3
        cmp eax, 4
        je .do_st4
        cmp eax, 5
        je .do_st5
        jmp .do_st6

    .close_none:
        mov edi, [rsp + frame.fd]
        cmp edi, 0
        jl .none
        call linux.close
    .none:
        xor eax, eax
    .done:
    end
    ret

.s_env_xauth: byte "XAUTHORITY=", 0
.s_env_home:  byte "HOME=", 0
.s_dot_xauth: byte "/.Xauthority", 0
x11_s_mit:    byte "MIT-MAGIC-COOKIE-1", 0

// _x11_handshake(rdi=X11Window*, rsi=title_cstr, rdx=cookie_ptr, ecx=cookie_len) -> rax=0 ok / -err
// Runs full X11 setup handshake, 32-bit visual scan, CreateColormap/CreateWindow/CreateGC,
// WM_CLASS/WM_NAME, EWMH/Motif/KDE atoms, CSD/Blur properties, WM_PROTOCOLS, and MapWindow.
_x11_handshake:
    frame save rbx, r12, r13, r14, r15, locals(tx: u8[256], setup: u8[12288], title: u64, cookie_ptr: u64, cookie_len: u32, setup_end: u32), align 16
        mov rbx, rdi                // X11Window*
        mov [rsp + frame.title], rsi
        mov [rsp + frame.cookie_ptr], rdx
        mov [rsp + frame.cookie_len], ecx
        mov r14d, [rbx + X11Window.width]
        mov r15d, [rbx + X11Window.height]

        // 1. Send X11 Connection Setup
        lea rdi, [rsp + frame.tx]
        mov esi, 64
        call mem.zero
        mov byte [rsp + frame.tx + 0], 'l'
        mov word [rsp + frame.tx + 2], 11
        mov word [rsp + frame.tx + 4], 0
        mov edx, 12
        cmp dword [rsp + frame.cookie_len], 16
        jne .send_setup
        mov rsi, [rsp + frame.cookie_ptr]
        test rsi, rsi
        jz .send_setup
        mov word [rsp + frame.tx + 6], 18
        mov word [rsp + frame.tx + 8], 16
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel x11_s_mit]
        mov edx, 18
        call mem.copy
        mov rsi, [rsp + frame.cookie_ptr]
        mov rax, [rsi + 0]
        mov [rsp + frame.tx + 32], rax
        mov rax, [rsi + 8]
        mov [rsp + frame.tx + 40], rax
        mov edx, 48
    .send_setup:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        call linux.write_all
        test rax, rax
        jl .fail_close

        // 2. Read 8-byte Setup Reply header + payload
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.setup]
        mov edx, 8
        call x11_read_exact
        test rax, rax
        jnz .fail_close
        cmp byte [rsp + frame.setup + 0], 1
        jne .fail_io
        movzx r12d, word [rsp + frame.setup + 6]
        shl r12d, 2
        cmp r12d, 12280
        ja .fail_io
        lea eax, [r12d + 8]
        mov [rsp + frame.setup_end], eax
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.setup + 8]
        mov edx, r12d
        call x11_read_exact
        test rax, rax
        jnz .fail_close

        // 3. Parse resource_id_base (+12), vendor_len (+24), num_formats (+29)
        mov eax, [rsp + frame.setup + 12]
        lea ecx, [eax + 1]
        mov [rbx + X11Window.wid], ecx
        lea ecx, [eax + 2]
        mov [rbx + X11Window.gc], ecx
        lea r13d, [eax + 3]         // candidate colormap XID

        movzx eax, word [rsp + frame.setup + 24]
        add eax, 3
        and eax, -4
        movzx ecx, byte [rsp + frame.setup + 29]
        shl ecx, 3
        lea r8d, [eax + ecx + 40]   // offset of first SCREEN inside setup[]
        lea eax, [r8d + 40]
        cmp eax, [rsp + frame.setup_end]
        ja .fail_io
        mov eax, [rsp + frame.setup + r8 + 0]
        mov [rbx + X11Window.root_win], eax
        mov eax, [rsp + frame.setup + r8 + 32]
        mov [rbx + X11Window.root_visual], eax
        mov [rbx + X11Window.visual], eax
        movzx eax, byte [rsp + frame.setup + r8 + 38]
        mov [rbx + X11Window.root_depth], eax
        mov [rbx + X11Window.depth], eax

        // 3b. Optional 32-bit TrueColor ARGB visual scan when WIN_CFG_ALPHA is requested
        test dword [rbx + X11Window.cfg_flags], wl.WIN_CFG_ALPHA
        jz .create_win
        movzx r9d, byte [rsp + frame.setup + r8 + 39] // allowed_depths_len
        lea r10d, [r8d + 40]        // cur offset in setup[]
        mov r11d, [rsp + frame.setup_end]
    .depth_lp:
        test r9d, r9d
        jz .create_win
        lea eax, [r10d + 8]
        cmp eax, r11d
        ja .create_win
        movzx ecx, byte [rsp + frame.setup + r10 + 0] // depth
        movzx edx, word [rsp + frame.setup + r10 + 2] // visuals_len
        add r10d, 8
        // Check visuals_len * 24 fits within setup_end
        lea eax, [edx + edx * 2]
        shl eax, 3                  // visuals_len * 24
        lea r8d, [r10d + eax]
        cmp r8d, r11d
        ja .create_win
        cmp ecx, 32
        jne .next_depth
        // Scan visuals at depth 32
        xor eax, eax
    .vis_lp:
        cmp eax, edx
        jae .next_depth
        lea ecx, [eax + eax * 2]
        shl ecx, 3
        add ecx, r10d
        cmp byte [rsp + frame.setup + rcx + 4], x11p.X11_VISUAL_TRUE_COLOR
        jne .vis_nx
        cmp dword [rsp + frame.setup + rcx + 8], 0x00ff0000
        jne .vis_nx
        cmp dword [rsp + frame.setup + rcx + 12], 0x0000ff00
        jne .vis_nx
        cmp dword [rsp + frame.setup + rcx + 16], 0x000000ff
        jne .vis_nx
        // Found 32-bit TrueColor ARGB visual!
        mov eax, [rsp + frame.setup + rcx + 0]
        mov [rbx + X11Window.visual], eax
        mov dword [rbx + X11Window.depth], 32
        mov [rbx + X11Window.colormap], r13d
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_ALPHA
        jmp .create_win
    .vis_nx:
        add eax, 1
        jmp .vis_lp
    .next_depth:
        mov r10d, r8d
        sub r9d, 1
        jmp .depth_lp

    .create_win:
        // 4. CreateColormap (if alpha) + CreateWindow + CreateGC
        test dword [rbx + X11Window.win_state], wl.WIN_STATE_ALPHA
        jz .cw_opaque

        // CreateColormap (16B at tx+0)
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CREATE_COLORMAP
        mov byte [rsp + frame.tx + 1], x11p.X11_COLORMAP_ALLOC_NONE
        mov word [rsp + frame.tx + 2], 4
        mov eax, [rbx + X11Window.colormap]
        mov [rsp + frame.tx + 4], eax
        mov eax, [rbx + X11Window.root_win]
        mov [rsp + frame.tx + 8], eax
        mov eax, [rbx + X11Window.visual]
        mov [rsp + frame.tx + 12], eax

        // CreateWindow (48B = 12 dwords at tx+16)
        mov byte [rsp + frame.tx + 16 + 0], x11p.X11_REQ_CREATE_WINDOW
        mov byte [rsp + frame.tx + 16 + 1], 32
        mov word [rsp + frame.tx + 16 + 2], 12
        mov eax, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 16 + 4], eax
        mov eax, [rbx + X11Window.root_win]
        mov [rsp + frame.tx + 16 + 8], eax
        mov word [rsp + frame.tx + 16 + 12], 0
        mov word [rsp + frame.tx + 16 + 14], 0
        mov [rsp + frame.tx + 16 + 16], r14w
        mov [rsp + frame.tx + 16 + 18], r15w
        mov word [rsp + frame.tx + 16 + 20], 0
        mov word [rsp + frame.tx + 16 + 22], x11p.X11_CLASS_INPUT_OUTPUT
        mov eax, [rbx + X11Window.visual]
        mov [rsp + frame.tx + 16 + 24], eax
        mov dword [rsp + frame.tx + 16 + 28], x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_BORDER_PIXEL | x11p.X11_CW_EVENT_MASK | x11p.X11_CW_COLORMAP
        mov dword [rsp + frame.tx + 16 + 32], 0
        mov dword [rsp + frame.tx + 16 + 36], 0
        mov dword [rsp + frame.tx + 16 + 40], x11p.X11_DEFAULT_EVENT_MASK
        mov eax, [rbx + X11Window.colormap]
        mov [rsp + frame.tx + 16 + 44], eax

        // CreateGC (16B at tx+64)
        mov byte [rsp + frame.tx + 64 + 0], x11p.X11_REQ_CREATE_GC
        mov byte [rsp + frame.tx + 64 + 1], 0
        mov word [rsp + frame.tx + 64 + 2], 4
        mov eax, [rbx + X11Window.gc]
        mov [rsp + frame.tx + 64 + 4], eax
        mov eax, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 64 + 8], eax
        mov dword [rsp + frame.tx + 64 + 12], 0

        mov edx, 80
        jmp .cw_send

    .cw_opaque:
        // CreateWindow (40B at tx+0)
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CREATE_WINDOW
        mov al, [rbx + X11Window.depth]
        mov [rsp + frame.tx + 1], al
        mov word [rsp + frame.tx + 2], 10
        mov eax, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], eax
        mov eax, [rbx + X11Window.root_win]
        mov [rsp + frame.tx + 8], eax
        mov word [rsp + frame.tx + 12], 0
        mov word [rsp + frame.tx + 14], 0
        mov [rsp + frame.tx + 16], r14w
        mov [rsp + frame.tx + 18], r15w
        mov word [rsp + frame.tx + 20], 0
        mov word [rsp + frame.tx + 22], x11p.X11_CLASS_INPUT_OUTPUT
        mov eax, [rbx + X11Window.visual]
        mov [rsp + frame.tx + 24], eax
        mov dword [rsp + frame.tx + 28], x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_EVENT_MASK
        mov dword [rsp + frame.tx + 32], 0x0010141e
        mov dword [rsp + frame.tx + 36], x11p.X11_DEFAULT_EVENT_MASK

        // CreateGC (16B at tx+40)
        mov byte [rsp + frame.tx + 40], x11p.X11_REQ_CREATE_GC
        mov byte [rsp + frame.tx + 41], 0
        mov word [rsp + frame.tx + 42], 4
        mov eax, [rbx + X11Window.gc]
        mov [rsp + frame.tx + 44], eax
        mov eax, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 48], eax
        mov dword [rsp + frame.tx + 52], 0
        mov edx, 56

    .cw_send:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        call linux.write_all
        test rax, rax
        jl .fail_close

        // 5. ChangeProperty WM_CLASS = "<app_id>\0<app_id>\0"
        mov rsi, [rbx + X11Window.app_id_ptr]
        test rsi, rsi
        jnz .got_cls
        lea rsi, [rel .s_wm_class]
    .got_cls:
        xor r12d, r12d
    .clen:
        cmp byte [rsi + r12], 0
        je .got_clen
        add r12d, 1
        cmp r12d, 56
        jb .clen
    .got_clen:
        lea r8d, [r12d + 1]
        lea r9d, [r8d + r8d]
        lea eax, [r9d + 3]
        and eax, -4
        lea ecx, [eax + 24]
        mov edx, ecx
        shr edx, 2
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov [rsp + frame.tx + 2], dx
        mov r10d, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], r10d
        mov dword [rsp + frame.tx + 8], x11p.X11_ATOM_WM_CLASS
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_STRING
        mov byte [rsp + frame.tx + 16], 8
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov [rsp + frame.tx + 20], r9d
        xor r10d, r10d
    .ccp:
        cmp r10d, r12d
        jae .cnul
        mov r11b, [rsi + r10]
        mov [rsp + frame.tx + 24 + r10], r11b
        lea edx, [r10d + r8d]
        mov [rsp + frame.tx + 24 + rdx], r11b
        add r10d, 1
        jmp .ccp
    .cnul:
        mov byte [rsp + frame.tx + 24 + r12], 0
        lea edx, [r12d + r8d]
        mov byte [rsp + frame.tx + 24 + rdx], 0
        mov r10d, r9d
    .cpad:
        cmp r10d, eax
        jae .csend
        mov byte [rsp + frame.tx + 24 + r10], 0
        add r10d, 1
        jmp .cpad
    .csend:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, ecx
        call linux.write_all
        test rax, rax
        jl .fail_close

        // 6. Optional ChangeProperty WM_NAME = title_cstr
        mov rsi, [rsp + frame.title]
        test rsi, rsi
        jz .do_atoms
        xor r12d, r12d
    .tlen:
        cmp byte [rsi + r12], 0
        je .got_tlen
        add r12d, 1
        cmp r12d, 120
        jb .tlen
    .got_tlen:
        test r12d, r12d
        jz .do_atoms
        lea eax, [r12d + 3]
        and eax, -4
        lea ecx, [eax + 24]
        mov edx, ecx
        shr edx, 2
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov [rsp + frame.tx + 2], dx
        mov r8d, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], r8d
        mov dword [rsp + frame.tx + 8], x11p.X11_ATOM_WM_NAME
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_STRING
        mov byte [rsp + frame.tx + 16], 8
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov [rsp + frame.tx + 20], r12d
        xor r8d, r8d
    .tcp:
        cmp r8d, r12d
        jae .tpad
        mov r9b, [rsi + r8]
        mov [rsp + frame.tx + 24 + r8], r9b
        add r8d, 1
        jmp .tcp
    .tpad:
        cmp r8d, eax
        jae .tsend
        mov byte [rsp + frame.tx + 24 + r8], 0
        add r8d, 1
        jmp .tpad
    .tsend:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, ecx
        call linux.write_all
        test rax, rax
        jl .fail_close

    .do_atoms:
        // 7. Intern WM_PROTOCOLS, WM_DELETE_WINDOW, EWMH/Motif/KDE atoms
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_wm_proto]
        mov edx, 12
        call x11_intern_atom
        mov [rbx + X11Window.wm_proto], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_wm_del]
        mov edx, 16
        call x11_intern_atom
        mov [rbx + X11Window.wm_delete], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_wtype]
        mov edx, 19
        call x11_intern_atom
        mov r12d, eax
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_wnorm]
        mov edx, 26
        call x11_intern_atom
        test r12d, r12d
        jz .intern_ewmh
        test eax, eax
        jz .intern_ewmh
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 7
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov [rsp + frame.tx + 8], r12d
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_ATOM
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 1
        mov [rsp + frame.tx + 24], eax
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 28
        call linux.write_all
        test rax, rax
        jl .fail_close

    .intern_ewmh:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_mr]
        mov edx, 18
        call x11_intern_atom
        mov [rbx + X11Window.atom_net_wm_moveresize], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_state]
        mov edx, 13
        call x11_intern_atom
        mov [rbx + X11Window.atom_net_wm_state], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_max_v]
        mov edx, 28
        call x11_intern_atom
        mov [rbx + X11Window.atom_net_wm_state_max_v], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_max_h]
        mov edx, 28
        call x11_intern_atom
        mov [rbx + X11Window.atom_net_wm_state_max_h], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_fs]
        mov edx, 24
        call x11_intern_atom
        mov [rbx + X11Window.atom_net_wm_state_fs], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_wm_chg]
        mov edx, 15
        call x11_intern_atom
        mov [rbx + X11Window.atom_wm_change_state], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_motif]
        mov edx, 15
        call x11_intern_atom
        mov [rbx + X11Window.atom_motif_wm_hints], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_kde_blur]
        mov edx, 30
        call x11_intern_atom
        mov [rbx + X11Window.atom_kde_blur], eax

        // 7b. CSD: _MOTIF_WM_HINTS = {2, 0, 0, 0, 0} if WIN_CFG_CSD
        test dword [rbx + X11Window.cfg_flags], wl.WIN_CFG_CSD
        jz .chk_blur
        mov eax, [rbx + X11Window.atom_motif_wm_hints]
        test eax, eax
        jz .chk_blur
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 11
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov [rsp + frame.tx + 8], eax
        mov [rsp + frame.tx + 12], eax
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 5
        mov dword [rsp + frame.tx + 24], x11p.X11_MWM_HINTS_DECORATIONS
        mov dword [rsp + frame.tx + 28], 0
        mov dword [rsp + frame.tx + 32], 0
        mov dword [rsp + frame.tx + 36], 0
        mov dword [rsp + frame.tx + 40], 0
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 44
        call linux.write_all
        test rax, rax
        jl .fail_close
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_CSD

    .chk_blur:
        // 7c. Blur: _KDE_NET_WM_BLUR_BEHIND_REGION (CARDINAL 32-bit, 0 items = whole window)
        test dword [rbx + X11Window.cfg_flags], wl.WIN_CFG_BLUR
        jz .do_map
        mov eax, [rbx + X11Window.atom_kde_blur]
        test eax, eax
        jz .do_map
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 6
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_CARDINAL
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 0
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .fail_close
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_BLUR

    .do_map:
        xor edx, edx
        cmp dword [rbx + X11Window.wm_proto], 0
        je .map_win
        mov eax, [rbx + X11Window.wm_delete]
        test eax, eax
        jz .map_win
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 7
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov ecx, [rbx + X11Window.wm_proto]
        mov [rsp + frame.tx + 8], ecx
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_ATOM
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 1
        mov [rsp + frame.tx + 24], eax
        mov edx, 28
    .map_win:
        mov byte [rsp + frame.tx + rdx + 0], x11p.X11_REQ_MAP_WINDOW
        mov byte [rsp + frame.tx + rdx + 1], 0
        mov word [rsp + frame.tx + rdx + 2], 2
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + rdx + 4], ecx
        add edx, 8
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        call linux.write_all
        test rax, rax
        jl .fail_close

        xor eax, eax
        jmp .done

    .fail_io:
        mov rax, -sys.EIO
    .fail_close:
        mov r12, rax
        mov rdi, rbx
        call x11_close
        mov rax, r12
    .done:
    end
    ret

.s_wm_class:  byte "kyogre", 0
.s_wm_proto:  byte "WM_PROTOCOLS", 0
.s_wm_del:    byte "WM_DELETE_WINDOW", 0
.s_net_wtype: byte "_NET_WM_WINDOW_TYPE", 0
.s_net_wnorm: byte "_NET_WM_WINDOW_TYPE_NORMAL", 0
.s_net_mr:    byte "_NET_WM_MOVERESIZE", 0
.s_net_state: byte "_NET_WM_STATE", 0
.s_net_max_v: byte "_NET_WM_STATE_MAXIMIZED_VERT", 0
.s_net_max_h: byte "_NET_WM_STATE_MAXIMIZED_HORZ", 0
.s_net_fs:    byte "_NET_WM_STATE_FULLSCREEN", 0
.s_wm_chg:    byte "WM_CHANGE_STATE", 0
.s_motif:     byte "_MOTIF_WM_HINTS", 0
.s_kde_blur:  byte "_KDE_NET_WM_BLUR_BEHIND_REGION", 0

// x11_open_fd(rdi=X11Window*, esi=fd, edx=w, ecx=h, r8=title_cstr, r9=input_ptr) -> rax=0 ok / -err
x11_open_fd:
    frame save rbx, r12, r13, r14, r15, locals(app_id: u64, title: u64, cfg: u32, fd: i32), align 16
        test rdi, rdi
        jz .bad
        test esi, esi
        js .bad
        test edx, edx
        jz .bad
        test ecx, ecx
        jz .bad
        mov rbx, rdi
        mov [rsp + frame.fd], esi
        mov r14d, edx
        mov r15d, ecx
        mov [rsp + frame.title], r8
        mov r12, r9
        mov rax, [rbx + X11Window.app_id_ptr]
        mov [rsp + frame.app_id], rax
        mov eax, [rbx + X11Window.cfg_flags]
        mov [rsp + frame.cfg], eax

        mov rdi, rbx
        mov esi, X11Window.SIZE
        call mem.zero
        mov rax, [rsp + frame.app_id]
        mov [rbx + X11Window.app_id_ptr], rax
        mov eax, [rsp + frame.cfg]
        mov [rbx + X11Window.cfg_flags], eax
        mov eax, [rsp + frame.fd]
        mov [rbx + X11Window.fd], eax
        mov [rbx + X11Window.input_ptr], r12
        mov [rbx + X11Window.width], r14d
        mov [rbx + X11Window.height], r15d
        mov dword [rbx + X11Window.last_btn], 1
        test r12, r12
        jz .hs
        mov rdi, r12
        mov esi, wl.LinuxInput.SIZE
        call mem.zero
        mov [r12 + wl.LinuxInput.client_w], r14d
        mov [r12 + wl.LinuxInput.client_h], r15d
    .hs:
        mov rdi, rbx
        mov rsi, [rsp + frame.title]
        xor edx, edx
        xor ecx, ecx
        call _x11_handshake
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_open(rdi=X11Window*, rsi=LinuxInput*, rdx=envp, ecx=width, r8d=height, r9=title_cstr) -> rax=0 ok / -err
x11_open:
    frame save rbx, r12, r13, r14, r15, locals(sa: sys.SockAddrUn, cookie: u8[16], disp_num: u8[16], title: u64, app_id: u64, cfg: u32, _p0: u32), align 16
        test rdi, rdi
        jz .bad
        test rdx, rdx
        jz .bad
        test ecx, ecx
        jz .bad
        test r8d, r8d
        jz .bad
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14d, ecx
        mov r15d, r8d
        mov [rsp + frame.title], r9
        mov rax, [rbx + X11Window.app_id_ptr]
        mov [rsp + frame.app_id], rax
        mov eax, [rbx + X11Window.cfg_flags]
        mov [rsp + frame.cfg], eax

        mov rdi, rbx
        mov esi, X11Window.SIZE
        call mem.zero
        mov rax, [rsp + frame.app_id]
        mov [rbx + X11Window.app_id_ptr], rax
        mov eax, [rsp + frame.cfg]
        mov [rbx + X11Window.cfg_flags], eax
        mov dword [rbx + X11Window.fd], -1
        mov [rbx + X11Window.input_ptr], r12
        mov [rbx + X11Window.width], r14d
        mov [rbx + X11Window.height], r15d
        mov dword [rbx + X11Window.last_btn], 1
        test r12, r12
        jz .no_inp_z
        mov rdi, r12
        mov esi, wl.LinuxInput.SIZE
        call mem.zero
        mov [r12 + wl.LinuxInput.client_w], r14d
        mov [r12 + wl.LinuxInput.client_h], r15d
    .no_inp_z:

        // 1. Parse DISPLAY from envp
        mov rdi, r13
        lea rsi, [rel .s_env_disp]
        call x11_env_lookup
        test rax, rax
        jz .no_disp
    .find_colon:
        mov cl, [rax]
        test cl, cl
        jz .no_disp
        add rax, 1
        cmp cl, ':'
        jne .find_colon
        xor ecx, ecx
    .cp_num:
        mov dl, [rax + rcx]
        cmp dl, '0'
        jb .got_num
        cmp dl, '9'
        ja .got_num
        cmp ecx, 10
        jae .got_num
        mov [rsp + frame.disp_num + rcx], dl
        add ecx, 1
        jmp .cp_num
    .got_num:
        test ecx, ecx
        jz .no_disp
        mov byte [rsp + frame.disp_num + rcx], 0
        mov r12d, ecx               // disp_num_len

        // 2. Connect AF_UNIX /tmp/.X11-unix/X<disp_num>
        lea rdi, [rsp + frame.sa]
        mov esi, sys.SockAddrUn.SIZE
        call mem.zero
        mov word [rsp + frame.sa + sys.SockAddrUn.sun_family], sys.AF_UNIX
        lea rdi, [rsp + frame.sa + sys.SockAddrUn.sun_path]
        lea rsi, [rel .s_x11_pfx]
        mov edx, 16
        call mem.copy
        lea rdi, [rsp + frame.sa + sys.SockAddrUn.sun_path + 16]
        lea rsi, [rsp + frame.disp_num]
        mov edx, r12d
        call mem.copy
        mov byte [rsp + frame.sa + sys.SockAddrUn.sun_path + 16 + r12], 0

        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        call linux.socket
        test rax, rax
        jl .done
        mov [rbx + X11Window.fd], eax

        mov edi, eax
        lea rsi, [rsp + frame.sa]
        lea edx, [r12d + 19]
        call linux.connect
        test rax, rax
        jl .fail_close

        // 3. Load optional MIT-MAGIC-COOKIE-1 and run shared handshake
        mov rdi, r13
        lea rsi, [rsp + frame.disp_num]
        mov edx, r12d
        lea rcx, [rsp + frame.cookie]
        call x11_load_xauth

        mov rdi, rbx
        mov rsi, [rsp + frame.title]
        lea rdx, [rsp + frame.cookie]
        mov ecx, eax
        call _x11_handshake
        jmp .done

    .fail_close:
        mov r12, rax
        mov rdi, rbx
        call x11_close
        mov rax, r12
        jmp .done
    .no_disp:
        mov rax, -sys.ENOENT
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

.s_env_disp: byte "DISPLAY=", 0
.s_x11_pfx:  byte "/tmp/.X11-unix/X"

// x11_poll(rdi=X11Window*, esi=timeout_ms) -> rax=0 ok / -err
x11_poll:
    frame save rbx, r12, locals(pfd: sys.PollFd), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12d, esi
        mov eax, [rbx + X11Window.fd]
        cmp eax, 0
        jl .bad

    .poll_once:
        mov eax, [rbx + X11Window.fd]
        mov [rsp + frame.pfd + sys.PollFd.fd], eax
        mov word [rsp + frame.pfd + sys.PollFd.events], sys.POLLIN
        mov word [rsp + frame.pfd + sys.PollFd.revents], 0
        lea rdi, [rsp + frame.pfd]
        mov esi, 1
        mov edx, r12d
        call linux.poll
        test rax, rax
        jl .poll_err
        jz .ok
        test word [rsp + frame.pfd + sys.PollFd.revents], sys.POLLERR | sys.POLLHUP
        jnz .hup

        mov eax, [rbx + X11Window.rx_len]
        mov edx, 32
        sub edx, eax
        lea rsi, [rbx + X11Window.rx_ev]
        add rsi, rax
        mov edi, [rbx + X11Window.fd]
        call linux.read
        test rax, rax
        jl .rd_err
        jz .hup
        add eax, [rbx + X11Window.rx_len]
        cmp eax, 32
        jb .partial
        mov dword [rbx + X11Window.rx_len], 0

        mov rdi, rbx
        lea rsi, [rbx + X11Window.rx_ev]
        call _x11_dispatch_ev

    .drain_more:
        xor r12d, r12d
        jmp .poll_once
    .partial:
        mov [rbx + X11Window.rx_len], eax
    .ok:
        xor eax, eax
        jmp .done
    .rd_err:
        cmp rax, -sys.EINTR
        je .drain_more
        cmp rax, -sys.EAGAIN
        je .ok
        jmp .done
    .poll_err:
        cmp rax, -sys.EINTR
        je .ok
        jmp .done
    .hup:
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .hup_ret
        mov dword [r8 + wl.LinuxInput.quit_req], 1
    .hup_ret:
        mov rax, -sys.EPIPE
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_pump(rdi=X11Window*, esi=timeout_ms) -> rax=0 ok / -err
x11_pump:
    jmp x11_poll

// x11_op(rdi=X11Window*, esi=op, rdx=arg0, rcx=arg1) -> rax=0 ok / -err
x11_op:
    frame save rbx, r12, r13, locals(tx: u8[160]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        cmp dword [rbx + X11Window.fd], 0
        jl .bad
        mov r12, rdx                // arg0
        mov r13, rcx                // arg1

        cmp esi, wl.WIN_OP_MOVE
        je .op_move
        cmp esi, wl.WIN_OP_RESIZE
        je .op_resize
        cmp esi, wl.WIN_OP_MINIMIZE
        je .op_min
        cmp esi, wl.WIN_OP_MAXIMIZE
        je .op_max
        cmp esi, wl.WIN_OP_FULLSCREEN
        je .op_fs
        cmp esi, wl.WIN_OP_SET_BLUR
        je .op_blur
        cmp esi, wl.WIN_OP_SET_TITLE
        je .op_title
        jmp .ok                     // SET_CURSOR, SET_MIN_SIZE, ACK_CONFIGURE -> 0

    .op_move:
        mov eax, [rbx + X11Window.atom_net_wm_moveresize]
        test eax, eax
        jz .ok
        mov ecx, x11p.X11_NET_WM_MOVERESIZE_MOVE
        jmp .do_moveresize

    .op_resize:
        mov eax, [rbx + X11Window.atom_net_wm_moveresize]
        test eax, eax
        jz .ok
        // Map XDG_TOPLEVEL_RESIZE_EDGE_* (1..10) -> EWMH direction (0..7)
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP_LEFT
        je .ed0
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP
        je .ed1
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP_RIGHT
        je .ed2
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_RIGHT
        je .ed3
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_RIGHT
        je .ed4
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM
        je .ed5
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_LEFT
        je .ed6
        cmp r12d, wl.XDG_TOPLEVEL_RESIZE_EDGE_LEFT
        je .ed7
        jmp .ok
    .ed0:
        mov ecx, 0
        jmp .do_moveresize
    .ed1:
        mov ecx, 1
        jmp .do_moveresize
    .ed2:
        mov ecx, 2
        jmp .do_moveresize
    .ed3:
        mov ecx, 3
        jmp .do_moveresize
    .ed4:
        mov ecx, 4
        jmp .do_moveresize
    .ed5:
        mov ecx, 5
        jmp .do_moveresize
    .ed6:
        mov ecx, 6
        jmp .do_moveresize
    .ed7:
        mov ecx, 7
    .do_moveresize:
        // UngrabPointer (8B at tx+0) + SendEvent (44B at tx+8) = 52B
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_UNGRAB_POINTER
        mov byte [rsp + frame.tx + 1], 0
        mov word [rsp + frame.tx + 2], 2
        mov dword [rsp + frame.tx + 4], x11p.X11_CURRENT_TIME

        mov byte [rsp + frame.tx + 8 + 0], x11p.X11_REQ_SEND_EVENT
        mov byte [rsp + frame.tx + 8 + 1], 0
        mov word [rsp + frame.tx + 8 + 2], 11
        mov edx, [rbx + X11Window.root_win]
        mov [rsp + frame.tx + 8 + 4], edx
        mov dword [rsp + frame.tx + 8 + 8], x11p.X11_EV_SUBSTRUCTURE_REDIRECT_MASK | x11p.X11_EV_SUBSTRUCTURE_NOTIFY_MASK
        mov byte [rsp + frame.tx + 8 + 12], x11p.X11_EVENT_CLIENT_MESSAGE
        mov byte [rsp + frame.tx + 8 + 13], 32
        mov word [rsp + frame.tx + 8 + 14], 0
        mov edx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 8 + 16], edx
        mov [rsp + frame.tx + 8 + 20], eax
        mov edx, [rbx + X11Window.last_root_x]
        mov [rsp + frame.tx + 8 + 24], edx
        mov edx, [rbx + X11Window.last_root_y]
        mov [rsp + frame.tx + 8 + 28], edx
        mov [rsp + frame.tx + 8 + 32], ecx
        mov edx, [rbx + X11Window.last_btn]
        mov [rsp + frame.tx + 8 + 36], edx
        mov dword [rsp + frame.tx + 8 + 40], 1
        mov edx, 52
        jmp .send_tx

    .op_min:
        mov eax, [rbx + X11Window.atom_wm_change_state]
        test eax, eax
        jz .ok
        mov dword [rsp + frame.tx + 24], x11p.X11_ICONIC_STATE
        mov dword [rsp + frame.tx + 28], 0
        mov dword [rsp + frame.tx + 32], 0
        mov dword [rsp + frame.tx + 36], 0
        mov dword [rsp + frame.tx + 40], 0
        jmp .build_send_ev

    .op_max:
        mov eax, [rbx + X11Window.atom_net_wm_state]
        test eax, eax
        jz .ok
        // Update local WIN_STATE_MAXIMIZED bit
        test r12d, r12d
        jz .max_clr
        cmp r12d, 1
        je .max_set
        xor dword [rbx + X11Window.win_state], wl.WIN_STATE_MAXIMIZED
        jmp .max_msg
    .max_clr:
        and dword [rbx + X11Window.win_state], 0xffffffff ^ wl.WIN_STATE_MAXIMIZED
        jmp .max_msg
    .max_set:
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_MAXIMIZED
    .max_msg:
        mov [rsp + frame.tx + 24], r12d
        mov ecx, [rbx + X11Window.atom_net_wm_state_max_v]
        mov [rsp + frame.tx + 28], ecx
        mov ecx, [rbx + X11Window.atom_net_wm_state_max_h]
        mov [rsp + frame.tx + 32], ecx
        mov dword [rsp + frame.tx + 36], 1
        mov dword [rsp + frame.tx + 40], 0
        jmp .build_send_ev

    .op_fs:
        mov eax, [rbx + X11Window.atom_net_wm_state]
        test eax, eax
        jz .ok
        test r12d, r12d
        jz .fs_clr
        cmp r12d, 1
        je .fs_set
        xor dword [rbx + X11Window.win_state], wl.WIN_STATE_FULLSCREEN
        jmp .fs_msg
    .fs_clr:
        and dword [rbx + X11Window.win_state], 0xffffffff ^ wl.WIN_STATE_FULLSCREEN
        jmp .fs_msg
    .fs_set:
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_FULLSCREEN
    .fs_msg:
        mov [rsp + frame.tx + 24], r12d
        mov ecx, [rbx + X11Window.atom_net_wm_state_fs]
        mov [rsp + frame.tx + 28], ecx
        mov dword [rsp + frame.tx + 32], 0
        mov dword [rsp + frame.tx + 36], 1
        mov dword [rsp + frame.tx + 40], 0

    .build_send_ev:
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_SEND_EVENT
        mov byte [rsp + frame.tx + 1], 0
        mov word [rsp + frame.tx + 2], 11
        mov edx, [rbx + X11Window.root_win]
        mov [rsp + frame.tx + 4], edx
        mov dword [rsp + frame.tx + 8], x11p.X11_EV_SUBSTRUCTURE_REDIRECT_MASK | x11p.X11_EV_SUBSTRUCTURE_NOTIFY_MASK
        mov byte [rsp + frame.tx + 12], x11p.X11_EVENT_CLIENT_MESSAGE
        mov byte [rsp + frame.tx + 13], 32
        mov word [rsp + frame.tx + 14], 0
        mov edx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 16], edx
        mov [rsp + frame.tx + 20], eax
        mov edx, 44
        jmp .send_tx

    .op_blur:
        mov eax, [rbx + X11Window.atom_kde_blur]
        test eax, eax
        jz .ok
        test r12, r12
        jz .blur_off
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 6
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_CARDINAL
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 0
        or dword [rbx + X11Window.win_state], wl.WIN_STATE_BLUR
        mov edx, 24
        jmp .send_tx
    .blur_off:
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_DELETE_PROPERTY
        mov byte [rsp + frame.tx + 1], 0
        mov word [rsp + frame.tx + 2], 3
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov [rsp + frame.tx + 8], eax
        and dword [rbx + X11Window.win_state], 0xffffffff ^ wl.WIN_STATE_BLUR
        mov edx, 12
        jmp .send_tx

    .op_title:
        test r12, r12
        jz .ok
        xor ecx, ecx
    .tlen:
        cmp byte [r12 + rcx], 0
        je .got_tlen
        add ecx, 1
        cmp ecx, 120
        jb .tlen
    .got_tlen:
        lea eax, [ecx + 3]
        and eax, -4
        lea edx, [eax + 24]
        mov r8d, edx
        shr r8d, 2
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov [rsp + frame.tx + 2], r8w
        mov r8d, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], r8d
        mov dword [rsp + frame.tx + 8], x11p.X11_ATOM_WM_NAME
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_STRING
        mov byte [rsp + frame.tx + 16], 8
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov [rsp + frame.tx + 20], ecx
        xor r8d, r8d
    .tcp:
        cmp r8d, ecx
        jae .tpad
        mov r9b, [r12 + r8]
        mov [rsp + frame.tx + 24 + r8], r9b
        add r8d, 1
        jmp .tcp
    .tpad:
        cmp r8d, eax
        jae .send_tx
        mov byte [rsp + frame.tx + 24 + r8], 0
        add r8d, 1
        jmp .tpad

    .send_tx:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        call linux.write_all
        test rax, rax
        jl .done
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_present_xrgb32(rdi=X11Window*, rsi=u32* xrgb_pixels) -> rax=0 ok / -err
// Sends width*height XRGB8888/ARGB8888 pixels via PutImage strips or horizontal tiles (<= 14688 B/req).
x11_present_xrgb32:
    frame save rbx, r12, r13, r14, r15, locals(hdr: u8[24], rows: u32, sbytes: u32, cur_x: u32, tile_w: u32), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        mov r12, rsi
        mov r13d, [rbx + X11Window.width]
        mov r14d, [rbx + X11Window.height]
        test r13d, r13d
        jz .bad
        test r14d, r14d
        jz .bad
        xor r15d, r15d              // cur_y = 0

        // Check if a full row fits in X11_STRIP_BUF_BYTES
        mov eax, r13d
        shl eax, 2
        cmp eax, X11_STRIP_BUF_BYTES
        ja .tile_row_lp

    .row_lp:
        cmp r15d, r14d
        jae .ok
        mov eax, X11_STRIP_BUF_BYTES
        xor edx, edx
        mov ecx, r13d
        shl ecx, 2
        div ecx
        mov ecx, r14d
        sub ecx, r15d
        cmp eax, ecx
        jbe .have_rows
        mov eax, ecx
    .have_rows:
        mov [rsp + frame.rows], eax
        mov ecx, r13d
        shl ecx, 2
        mul ecx
        mov [rsp + frame.sbytes], eax
        lea ecx, [eax + 24]
        shr ecx, 2

        mov byte [rsp + frame.hdr + 0], x11p.X11_REQ_PUT_IMAGE
        mov byte [rsp + frame.hdr + 1], x11p.X11_IMAGE_ZPIXMAP
        mov [rsp + frame.hdr + 2], cx
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.hdr + 4], ecx
        mov ecx, [rbx + X11Window.gc]
        mov [rsp + frame.hdr + 8], ecx
        mov [rsp + frame.hdr + 12], r13w
        mov ax, [rsp + frame.rows]
        mov [rsp + frame.hdr + 14], ax
        mov word [rsp + frame.hdr + 16], 0
        mov [rsp + frame.hdr + 18], r15w
        mov byte [rsp + frame.hdr + 20], 0
        mov cl, [rbx + X11Window.depth]
        mov [rsp + frame.hdr + 21], cl
        mov word [rsp + frame.hdr + 22], 0

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.hdr]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .done

        mov edi, [rbx + X11Window.fd]
        mov rsi, r12
        mov edx, [rsp + frame.sbytes]
        call linux.write_all
        test rax, rax
        jl .done

        mov eax, [rsp + frame.sbytes]
        add r12, rax
        add r15d, [rsp + frame.rows]
        jmp .row_lp

    // Wide row (> 3672 px): chunk horizontally across sub-row tiles
    .tile_row_lp:
        cmp r15d, r14d
        jae .ok
        mov dword [rsp + frame.cur_x], 0
    .tile_x_lp:
        mov eax, [rsp + frame.cur_x]
        cmp eax, r13d
        jae .tile_next_y
        mov ecx, r13d
        sub ecx, eax
        cmp ecx, X11_STRIP_BUF_PIXELS
        jbe .tw_ok
        mov ecx, X11_STRIP_BUF_PIXELS
    .tw_ok:
        mov [rsp + frame.tile_w], ecx
        mov eax, ecx
        shl eax, 2
        mov [rsp + frame.sbytes], eax
        lea ecx, [eax + 24]
        shr ecx, 2

        mov byte [rsp + frame.hdr + 0], x11p.X11_REQ_PUT_IMAGE
        mov byte [rsp + frame.hdr + 1], x11p.X11_IMAGE_ZPIXMAP
        mov [rsp + frame.hdr + 2], cx
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.hdr + 4], ecx
        mov ecx, [rbx + X11Window.gc]
        mov [rsp + frame.hdr + 8], ecx
        mov ax, [rsp + frame.tile_w]
        mov [rsp + frame.hdr + 12], ax
        mov word [rsp + frame.hdr + 14], 1
        mov ax, [rsp + frame.cur_x]
        mov [rsp + frame.hdr + 16], ax
        mov [rsp + frame.hdr + 18], r15w
        mov byte [rsp + frame.hdr + 20], 0
        mov cl, [rbx + X11Window.depth]
        mov [rsp + frame.hdr + 21], cl
        mov word [rsp + frame.hdr + 22], 0

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.hdr]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .done

        mov edi, [rbx + X11Window.fd]
        mov rsi, r12
        mov edx, [rsp + frame.sbytes]
        call linux.write_all
        test rax, rax
        jl .done

        mov eax, [rsp + frame.sbytes]
        add r12, rax
        mov eax, [rsp + frame.tile_w]
        add [rsp + frame.cur_x], eax
        jmp .tile_x_lp
    .tile_next_y:
        add r15d, 1
        jmp .tile_row_lp

    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_present_argb32(rdi=X11Window*, rsi=u32* argb_pixels) -> rax=0 ok / -err
// Sends premultiplied 0xAARRGGBB using win.depth (32 if ALPHA, else root_depth).
x11_present_argb32:
    jmp x11_present_xrgb32

// x11_present_rgba32(rdi=X11Window*, rsi=u32* rgba_pixels) -> rax=0 ok / -err
// Swizzles RGBA8 (0xAABBGGRR) -> ARGB8888 (if ALPHA) or XRGB8888 (opaque) into strip_buf,
// chunking horizontally for wide rows so strip_buf can NEVER overrun.
x11_present_rgba32:
    frame save rbx, r12, r13, r14, r15, locals(hdr: u8[24], rows: u32, sbytes: u32, cur_x: u32, tile_w: u32, alpha_or: u32, _p0: u32), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        mov r12, rsi
        mov r13d, [rbx + X11Window.width]
        mov r14d, [rbx + X11Window.height]
        test r13d, r13d
        jz .bad
        test r14d, r14d
        jz .bad
        xor r15d, r15d

        // alpha_or = 0 if WIN_STATE_ALPHA else 0xff000000
        mov eax, 0xff000000
        test dword [rbx + X11Window.win_state], wl.WIN_STATE_ALPHA
        jz .set_aor
        xor eax, eax
    .set_aor:
        mov [rsp + frame.alpha_or], eax

        mov eax, r13d
        shl eax, 2
        cmp eax, X11_STRIP_BUF_BYTES
        ja .tile_row_lp

    .row_lp:
        cmp r15d, r14d
        jae .ok
        mov eax, X11_STRIP_BUF_BYTES
        xor edx, edx
        mov ecx, r13d
        shl ecx, 2
        div ecx
        mov ecx, r14d
        sub ecx, r15d
        cmp eax, ecx
        jbe .have_rows
        mov eax, ecx
    .have_rows:
        mov [rsp + frame.rows], eax
        mov ecx, r13d
        shl ecx, 2
        mul ecx
        mov [rsp + frame.sbytes], eax

        mov ecx, eax
        shr ecx, 2
        lea r8, [rbx + X11Window.strip_buf]
        mov r9d, [rsp + frame.alpha_or]
        xor edx, edx
    .swiz:
        mov eax, [r12 + rdx * 4]
        bswap eax
        ror eax, 8
        or eax, r9d
        mov [r8 + rdx * 4], eax
        add edx, 1
        cmp edx, ecx
        jb .swiz

        mov eax, [rsp + frame.sbytes]
        lea ecx, [eax + 24]
        shr ecx, 2
        mov byte [rsp + frame.hdr + 0], x11p.X11_REQ_PUT_IMAGE
        mov byte [rsp + frame.hdr + 1], x11p.X11_IMAGE_ZPIXMAP
        mov [rsp + frame.hdr + 2], cx
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.hdr + 4], ecx
        mov ecx, [rbx + X11Window.gc]
        mov [rsp + frame.hdr + 8], ecx
        mov [rsp + frame.hdr + 12], r13w
        mov ax, [rsp + frame.rows]
        mov [rsp + frame.hdr + 14], ax
        mov word [rsp + frame.hdr + 16], 0
        mov [rsp + frame.hdr + 18], r15w
        mov byte [rsp + frame.hdr + 20], 0
        mov cl, [rbx + X11Window.depth]
        mov [rsp + frame.hdr + 21], cl
        mov word [rsp + frame.hdr + 22], 0

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.hdr]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .done

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rbx + X11Window.strip_buf]
        mov edx, [rsp + frame.sbytes]
        call linux.write_all
        test rax, rax
        jl .done

        mov eax, [rsp + frame.sbytes]
        add r12, rax
        add r15d, [rsp + frame.rows]
        jmp .row_lp

    // Wide row (> 3672 px): tile horizontally into strip_buf
    .tile_row_lp:
        cmp r15d, r14d
        jae .ok
        mov dword [rsp + frame.cur_x], 0
    .tile_x_lp:
        mov eax, [rsp + frame.cur_x]
        cmp eax, r13d
        jae .tile_next_y
        mov ecx, r13d
        sub ecx, eax
        cmp ecx, X11_STRIP_BUF_PIXELS
        jbe .tw_ok
        mov ecx, X11_STRIP_BUF_PIXELS
    .tw_ok:
        mov [rsp + frame.tile_w], ecx
        mov eax, ecx
        shl eax, 2
        mov [rsp + frame.sbytes], eax

        lea r8, [rbx + X11Window.strip_buf]
        mov r9d, [rsp + frame.alpha_or]
        xor edx, edx
    .tswiz:
        mov eax, [r12 + rdx * 4]
        bswap eax
        ror eax, 8
        or eax, r9d
        mov [r8 + rdx * 4], eax
        add edx, 1
        cmp edx, ecx
        jb .tswiz

        mov eax, [rsp + frame.sbytes]
        lea ecx, [eax + 24]
        shr ecx, 2
        mov byte [rsp + frame.hdr + 0], x11p.X11_REQ_PUT_IMAGE
        mov byte [rsp + frame.hdr + 1], x11p.X11_IMAGE_ZPIXMAP
        mov [rsp + frame.hdr + 2], cx
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.hdr + 4], ecx
        mov ecx, [rbx + X11Window.gc]
        mov [rsp + frame.hdr + 8], ecx
        mov ax, [rsp + frame.tile_w]
        mov [rsp + frame.hdr + 12], ax
        mov word [rsp + frame.hdr + 14], 1
        mov ax, [rsp + frame.cur_x]
        mov [rsp + frame.hdr + 16], ax
        mov [rsp + frame.hdr + 18], r15w
        mov byte [rsp + frame.hdr + 20], 0
        mov cl, [rbx + X11Window.depth]
        mov [rsp + frame.hdr + 21], cl
        mov word [rsp + frame.hdr + 22], 0

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.hdr]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .done

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rbx + X11Window.strip_buf]
        mov edx, [rsp + frame.sbytes]
        call linux.write_all
        test rax, rax
        jl .done

        mov eax, [rsp + frame.sbytes]
        add r12, rax
        mov eax, [rsp + frame.tile_w]
        add [rsp + frame.cur_x], eax
        jmp .tile_x_lp
    .tile_next_y:
        add r15d, 1
        jmp .tile_row_lp

    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_resize(rdi=X11Window*, esi=new_w, edx=new_h) -> rax=0 ok / -err
x11_resize:
    test rdi, rdi
    jz .bad
    test esi, esi
    jz .bad
    test edx, edx
    jz .bad
    cmp esi, 16384
    ja .bad
    cmp edx, 16384
    ja .bad
    mov [rdi + X11Window.width], esi
    mov [rdi + X11Window.height], edx
    xor eax, eax
    ret
.bad:
    mov rax, -sys.EINVAL
    ret

// x11_close(rdi=X11Window*) -> rax=0
x11_close:
    frame save rbx, align 16
        test rdi, rdi
        jz .done
        mov rbx, rdi
        mov edi, [rbx + X11Window.fd]
        cmp edi, 0
        jl .done
        call linux.close
        mov dword [rbx + X11Window.fd], -1
    .done:
        xor eax, eax
    end
    ret

// x11_get_keyboard_mapping(rdi=X11Window*, esi=first_keycode, edx=count, rcx=u32* out_syms, r8d=out_cap) -> rax=syms_per_keycode or -err
x11_get_keyboard_mapping:
    frame save rbx, r12, r13, r14, r15, locals(req: u8[8], rx: u8[32], drain: u8[256]), align 16
        test rdi, rdi
        jz .bad
        test rcx, rcx
        jz .bad
        test edx, edx
        jz .bad
        cmp edx, 255
        ja .bad
        mov rbx, rdi
        cmp dword [rbx + X11Window.fd], 0
        jl .bad
        mov r12, rcx                // out_syms
        mov r13d, r8d               // out_cap
        mov byte [rsp + frame.req + 0], x11p.X11_REQ_GET_KEYBOARD_MAPPING
        mov byte [rsp + frame.req + 1], 0
        mov word [rsp + frame.req + 2], 2
        mov [rsp + frame.req + 4], sil
        mov [rsp + frame.req + 5], dl
        mov word [rsp + frame.req + 6], 0

        // If a partial event was buffered in rx_ev, finish and dispatch it first
        mov eax, [rbx + X11Window.rx_len]
        test eax, eax
        jz .send_req
        mov edx, 32
        sub edx, eax
        lea rsi, [rbx + X11Window.rx_ev]
        add rsi, rax
        mov edi, [rbx + X11Window.fd]
        call x11_read_exact
        test rax, rax
        jnz .done
        mov dword [rbx + X11Window.rx_len], 0
        mov rdi, rbx
        lea rsi, [rbx + X11Window.rx_ev]
        call _x11_dispatch_ev

    .send_req:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.req]
        mov edx, 8
        call linux.write_all
        test rax, rax
        jl .done

    .rd_lp:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.rx]
        mov edx, 32
        call x11_read_exact
        test rax, rax
        jnz .done
        movzx eax, byte [rsp + frame.rx + 0]
        cmp eax, 1
        je .got_reply
        test eax, eax
        jz .fail_io
        // Queue intervening 32B event into FIFO instead of dropping it
        mov rdi, rbx
        lea rsi, [rsp + frame.rx]
        call _x11_dispatch_ev
        jmp .rd_lp

    .got_reply:
        movzx r14d, byte [rsp + frame.rx + 1] // syms_per_keycode
        mov r15d, [rsp + frame.rx + 4]        // extra_dwords
        mov eax, r15d
        cmp eax, r13d
        jbe .cp_cnt
        mov eax, r13d
    .cp_cnt:
        sub r15d, eax               // remaining dwords to drain
        shl eax, 2                  // copy_bytes
        test eax, eax
        jz .drain_lp
        mov edi, [rbx + X11Window.fd]
        mov rsi, r12
        mov edx, eax
        call x11_read_exact
        test rax, rax
        jnz .done
    .drain_lp:
        test r15d, r15d
        jz .ret_syms
        mov eax, r15d
        cmp eax, 64
        jbe .dr_cnt
        mov eax, 64
    .dr_cnt:
        sub r15d, eax
        shl eax, 2
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.drain]
        mov edx, eax
        call x11_read_exact
        test rax, rax
        jnz .done
        jmp .drain_lp
    .ret_syms:
        mov eax, r14d
        jmp .done
    .fail_io:
        mov rax, -sys.EIO
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

end

// ============================================================================
// AArch64 Implementation (AAPCS64)
// ============================================================================
elseif_arch aarch64

contract x11_env_lookup
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x6, flags
    stack_max 0
    stack_net 0
end

contract x11_set_app_id
    inputs    x0, x1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_set_config
    inputs    x0, x1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_fd
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_state
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_has_blur
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract x11_next_event
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x7, flags
    stack_max 0
    stack_net 0
end

contract _x11_push_ev
    inputs    x0, x1, x2, x3, x4, x5
    outputs   none
    clobbers  x6..x10, flags
    stack_max 0
    stack_net 0
end

contract _x11_dispatch_ev
    inputs    x0, x1
    outputs   none
    clobbers  x0..x10, flags
    stack_max 48
    stack_net 0
end

contract x11_read_exact
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 48
    stack_net 0
end

contract x11_intern_atom
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 224
    stack_net 0
end

contract x11_load_xauth
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 2560
    stack_net 0
end

contract _x11_handshake
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 640
    stack_net 0
end

contract x11_open_fd
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 768
    stack_net 0
end

contract x11_open
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 2816
    stack_net 0
end

contract x11_poll
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 160
    stack_net 0
end

contract x11_pump
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 160
    stack_net 0
end

contract x11_op
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 288
    stack_net 0
end

contract x11_present_xrgb32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 160
    stack_net 0
end

contract x11_present_argb32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 160
    stack_net 0
end

contract x11_present_rgba32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 160
    stack_net 0
end

contract x11_resize
    inputs    x0, x1, x2
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract x11_close
    inputs    x0
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 48
    stack_net 0
end

contract x11_get_keyboard_mapping
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x10, flags
    stack_max 448
    stack_net 0
end

region text, align=4

// x11_env_lookup(x0=char** envp, x1=key_with_eq_cstr) -> x0=val_cstr or 0
align 4
x11_env_lookup:
    cbz x0, .nf
    cbz x1, .nf
.elp:
    ldr x2, [x0]
    cbz x2, .nf
    mov x3, x1
    mov x4, x2
.clp:
    ldrb w5, [x3]
    cbz w5, .hit
    ldrb w6, [x4]
    cmp w5, w6
    b.ne .nx
    add x3, x3, 1
    add x4, x4, 1
    b .clp
.hit:
    mov x0, x4
    ret
.nx:
    add x0, x0, 8
    b .elp
.nf:
    mov x0, 0
    ret

// x11_set_app_id(x0=X11Window*, x1=app_id_cstr)
align 4
x11_set_app_id:
    cbz x0, .done
    str x1, [x0, X11Window.app_id_ptr]
.done:
    ret

// x11_set_config(x0=X11Window*, w1=cfg_flags)
align 4
x11_set_config:
    cbz x0, .done
    str w1, [x0, X11Window.cfg_flags]
.done:
    ret

// x11_fd(x0=X11Window*) -> w0=fd or -1
align 4
x11_fd:
    cbz x0, .none
    ldr w0, [x0, X11Window.fd]
    ret
.none:
    mov w0, -1
    ret

// x11_state(x0=X11Window*) -> w0=wl.WIN_STATE_*
align 4
x11_state:
    cbz x0, .zero
    ldr w0, [x0, X11Window.win_state]
    ret
.zero:
    mov w0, 0
    ret

// x11_has_blur(x0=X11Window*) -> x0=1 if _KDE_NET_WM_BLUR_BEHIND_REGION atom interned, else 0
align 4
x11_has_blur:
    cbz x0, .zero
    ldr w1, [x0, X11Window.atom_kde_blur]
    cbz w1, .zero
    mov x0, 1
    ret
.zero:
    mov x0, 0
    ret

// x11_next_event(x0=X11Window*, x1=wl.InputEvent*) -> x0=1 popped / 0 empty
align 4
x11_next_event:
    cbz x0, .empty
    cbz x1, .empty
    ldr w2, [x0, X11Window.ev_count]
    cbz w2, .empty
    ldr w3, [x0, X11Window.ev_head]
    add w4, w3, w3, lsl 1
    lsl x4, x4, 3                   // ev_head * 24
    add x5, x0, X11Window.ev_fifo
    add x5, x5, x4
    ldr x6, [x5, 0]
    str x6, [x1, 0]
    ldr x6, [x5, 8]
    str x6, [x1, 8]
    ldr x6, [x5, 16]
    str x6, [x1, 16]
    add w3, w3, 1
    and w3, w3, wl.WIN_EV_FIFO_MASK
    str w3, [x0, X11Window.ev_head]
    sub w2, w2, 1
    str w2, [x0, X11Window.ev_count]
    mov x0, 1
    ret
.empty:
    mov x0, 0
    ret

// _x11_push_ev(x0=X11Window*, w1=type, w2=code, w3=val, w4=aux, x5=(time<<32)|mods)
align 4
_x11_push_ev:
    ldr w6, [x0, X11Window.ev_count]
    cmp w6, wl.WIN_EV_FIFO_CAP
    b.lo .has_room
    ldr w7, [x0, X11Window.ev_head]
    add w7, w7, 1
    and w7, w7, wl.WIN_EV_FIFO_MASK
    str w7, [x0, X11Window.ev_head]
    mov w6, wl.WIN_EV_FIFO_CAP - 1
.has_room:
    ldr w7, [x0, X11Window.ev_tail]
    add w8, w7, w7, lsl 1
    lsl x8, x8, 3                   // ev_tail * 24
    add x9, x0, X11Window.ev_fifo
    add x9, x9, x8
    str w1, [x9, 0]
    str w2, [x9, 4]
    str w3, [x9, 8]
    str w4, [x9, 12]
    str x5, [x9, 16]
    add w7, w7, 1
    and w7, w7, wl.WIN_EV_FIFO_MASK
    str w7, [x0, X11Window.ev_tail]
    add w6, w6, 1
    str w6, [x0, X11Window.ev_count]
    ret

// _x11_dispatch_ev(x0=X11Window*, x1=u8* ev32)
align 4
_x11_dispatch_ev:
    frame save x19, x20, x30, align 16
        mov x19, x0
        mov x20, x1
        ldrb w2, [x20, 0]
        and w2, w2, 0x7f
        cmp w2, x11p.X11_EVENT_KEY_PRESS
        b.eq .ev_kdown
        cmp w2, x11p.X11_EVENT_KEY_RELEASE
        b.eq .ev_kup
        cmp w2, x11p.X11_EVENT_BUTTON_PRESS
        b.eq .ev_bdown
        cmp w2, x11p.X11_EVENT_BUTTON_RELEASE
        b.eq .ev_bup
        cmp w2, x11p.X11_EVENT_MOTION_NOTIFY
        b.eq .ev_motion
        cmp w2, x11p.X11_EVENT_ENTER_NOTIFY
        b.eq .ev_enter
        cmp w2, x11p.X11_EVENT_LEAVE_NOTIFY
        b.eq .ev_leave
        cmp w2, x11p.X11_EVENT_FOCUS_IN
        b.eq .ev_fin
        cmp w2, x11p.X11_EVENT_FOCUS_OUT
        b.eq .ev_fout
        cmp w2, x11p.X11_EVENT_EXPOSE
        b.eq .ev_expose
        cmp w2, x11p.X11_EVENT_CONFIGURE
        b.eq .ev_cfg
        cmp w2, x11p.X11_EVENT_CLIENT_MESSAGE
        b.eq .ev_cmsg
        cmp w2, x11p.X11_EVENT_MAPPING_NOTIFY
        b.eq .ev_map
        b .done

    .ev_kdown:
        ldrb w2, [x20, 1]
        sub w2, w2, x11p.X11_EVDEV_KEYCODE_OFFSET
        and w2, w2, 0xff
        ldrh w6, [x20, 28]
        str w6, [x19, X11Window.last_mods]
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .kd_fifo
        add x8, x7, wl.LinuxInput.key_down
        ldrb w9, [x8, x2]
        orr w9, w9, 3
        strb w9, [x8, x2]
        cmp w2, wl.LINUX_KEY_ESC
        b.ne .kd_fifo
        ldr w9, [x19, X11Window.cfg_flags]
        tst w9, wl.WIN_CFG_NO_ESC_QUIT
        b.ne .kd_fifo
        mov w9, 1
        str w9, [x7, wl.LinuxInput.quit_req]
    .kd_fifo:
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        mov x0, x19
        mov w1, wl.WIN_EV_KEY
        mov w3, 1
        mov w4, 0
        bl _x11_push_ev
        b .done

    .ev_kup:
        ldrb w2, [x20, 1]
        sub w2, w2, x11p.X11_EVDEV_KEYCODE_OFFSET
        and w2, w2, 0xff
        ldrh w6, [x20, 28]
        str w6, [x19, X11Window.last_mods]
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .ku_fifo
        add x8, x7, wl.LinuxInput.key_down
        ldrb w9, [x8, x2]
        and w9, w9, 2
        strb w9, [x8, x2]
    .ku_fifo:
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        mov x0, x19
        mov w1, wl.WIN_EV_KEY
        mov w3, 0
        mov w4, 0
        bl _x11_push_ev
        b .done

    .ev_bdown:
        ldrb w3, [x20, 1]
        ldrh w6, [x20, 28]
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        cmp w3, 4
        b.eq .scr_up
        cmp w3, 5
        b.eq .scr_dn
        cmp w3, 6
        b.eq .scr_lt
        cmp w3, 7
        b.eq .scr_rt
        ldrsh w7, [x20, 20]
        str w7, [x19, X11Window.last_root_x]
        ldrsh w7, [x20, 22]
        str w7, [x19, X11Window.last_root_y]
        str w3, [x19, X11Window.last_btn]
        mov w2, 1
        cmp w3, 1
        b.eq .bd_map
        mov w2, 4
        cmp w3, 2
        b.eq .bd_map
        mov w2, 2
        cmp w3, 3
        b.eq .bd_map
        mov w2, w3
        b .bd_fifo
    .bd_map:
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .bd_fifo
        ldr w8, [x7, wl.LinuxInput.mouse_buttons]
        orr w8, w8, w2
        orr w8, w8, w2, lsl 8
        str w8, [x7, wl.LinuxInput.mouse_buttons]
    .bd_fifo:
        mov x0, x19
        mov w1, wl.WIN_EV_BUTTON
        mov w3, 1
        mov w4, 0
        bl _x11_push_ev
        b .done

    .scr_up:
        mov w2, wl.WL_POINTER_AXIS_VERTICAL
        mov w3, -256
        b .scr_push
    .scr_dn:
        mov w2, wl.WL_POINTER_AXIS_VERTICAL
        mov w3, 256
        b .scr_push
    .scr_lt:
        mov w2, wl.WL_POINTER_AXIS_HORIZONTAL
        mov w3, -256
        b .scr_push
    .scr_rt:
        mov w2, wl.WL_POINTER_AXIS_HORIZONTAL
        mov w3, 256
    .scr_push:
        mov x0, x19
        mov w1, wl.WIN_EV_SCROLL
        mov w4, 0
        bl _x11_push_ev
        b .done

    .ev_bup:
        ldrb w3, [x20, 1]
        cmp w3, 4
        b.lo .bu_norm
        cmp w3, 7
        b.ls .done
    .bu_norm:
        ldrh w6, [x20, 28]
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        mov w2, 1
        cmp w3, 1
        b.eq .bu_map
        mov w2, 4
        cmp w3, 2
        b.eq .bu_map
        mov w2, 2
        cmp w3, 3
        b.eq .bu_map
        mov w2, w3
        b .bu_fifo
    .bu_map:
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .bu_fifo
        ldr w8, [x7, wl.LinuxInput.mouse_buttons]
        bic w8, w8, w2
        str w8, [x7, wl.LinuxInput.mouse_buttons]
    .bu_fifo:
        mov x0, x19
        mov w1, wl.WIN_EV_BUTTON
        mov w3, 0
        mov w4, 0
        bl _x11_push_ev
        b .done

    .ev_motion:
        ldrsh w7, [x20, 20]
        str w7, [x19, X11Window.last_root_x]
        ldrsh w7, [x20, 22]
        str w7, [x19, X11Window.last_root_y]
        ldrsh w3, [x20, 24]
        ldrsh w4, [x20, 26]
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .mo_fifo
        str w3, [x7, wl.LinuxInput.mouse_x]
        str w4, [x7, wl.LinuxInput.mouse_y]
    .mo_fifo:
        ldrh w6, [x20, 28]
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        mov x0, x19
        mov w1, wl.WIN_EV_MOTION
        mov w2, 0
        bl _x11_push_ev
        b .done

    .ev_enter:
        ldrsh w3, [x20, 24]
        ldrsh w4, [x20, 26]
        ldrh w6, [x20, 28]
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        mov x0, x19
        mov w1, wl.WIN_EV_ENTER
        mov w2, 0
        bl _x11_push_ev
        b .done

    .ev_leave:
        ldrh w6, [x20, 28]
        ldr w5, [x20, 4]
        orr x5, x6, x5, lsl 32
        mov x0, x19
        mov w1, wl.WIN_EV_LEAVE
        mov w2, 0
        mov w3, 0
        mov w4, 0
        bl _x11_push_ev
        b .done

    .ev_fin:
        ldr w7, [x19, X11Window.win_state]
        movi w8, wl.WIN_STATE_FOCUSED | wl.WIN_STATE_ACTIVATED
        orr w7, w7, w8
        str w7, [x19, X11Window.win_state]
        mov x0, x19
        mov w1, wl.WIN_EV_FOCUS
        mov w2, 0
        mov w3, 1
        mov w4, 0
        mov x5, 0
        bl _x11_push_ev
        b .done

    .ev_fout:
        ldr w7, [x19, X11Window.win_state]
        movi w8, wl.WIN_STATE_FOCUSED | wl.WIN_STATE_ACTIVATED
        bic w7, w7, w8
        str w7, [x19, X11Window.win_state]
        mov x0, x19
        mov w1, wl.WIN_EV_FOCUS
        mov w2, 0
        mov w3, 0
        mov w4, 0
        mov x5, 0
        bl _x11_push_ev
        b .done

    .ev_expose:
        ldrh w3, [x20, 12]
        ldrh w4, [x20, 14]
        mov x0, x19
        mov w1, wl.WIN_EV_EXPOSE
        mov w2, 0
        mov x5, 0
        bl _x11_push_ev
        b .done

    .ev_cfg:
        ldrh w3, [x20, 20]
        ldrh w4, [x20, 22]
        cbz w3, .done
        cbz w4, .done
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .cfg_fifo
        str w3, [x7, wl.LinuxInput.client_w]
        str w4, [x7, wl.LinuxInput.client_h]
        mov w8, 1
        str w8, [x7, wl.LinuxInput.resized]
    .cfg_fifo:
        mov x0, x19
        mov w1, wl.WIN_EV_CONFIGURE
        ldr w2, [x19, X11Window.win_state]
        mov x5, 0
        bl _x11_push_ev
        b .done

    .ev_cmsg:
        ldr w7, [x19, X11Window.wm_delete]
        cbz w7, .done
        ldr w8, [x20, 12]
        cmp w8, w7
        b.ne .done
        ldr x7, [x19, X11Window.input_ptr]
        cbz x7, .cm_fifo
        mov w8, 1
        str w8, [x7, wl.LinuxInput.quit_req]
    .cm_fifo:
        mov x0, x19
        mov w1, wl.WIN_EV_CLOSE
        mov w2, 0
        mov w3, 0
        mov w4, 0
        mov x5, 0
        bl _x11_push_ev
        b .done

    .ev_map:
        ldrb w2, [x20, 4]
        ldrb w3, [x20, 5]
        ldrb w4, [x20, 6]
        mov x0, x19
        mov w1, wl.WIN_EV_KEYMAP
        mov x5, 0
        bl _x11_push_ev

    .done:
    end
    ret

// x11_read_exact(w0=fd, x1=buf, x2=len) -> x0=0 ok / -err
align 4
x11_read_exact:
    frame save x19, x20, x21, x30, align 16
        mov w19, w0
        mov x20, x1
        mov x21, x2
    .lp:
        cbz x21, .ok
        mov w0, w19
        mov x1, x20
        mov x2, x21
        bl linux.read
        cmp x0, 0
        b.gt .adv
        b.eq .eof
        cmn x0, sys.EINTR
        b.eq .lp
        b .done
    .adv:
        add x20, x20, x0
        sub x21, x21, x0
        b .lp
    .eof:
        mov x0, -sys.EPIPE
        b .done
    .ok:
        mov x0, 0
    .done:
    end
    ret

// x11_intern_atom(w0=fd, x1=name_cstr, w2=name_len) -> x0=atom_id (0 on error)
align 4
x11_intern_atom:
    frame save x19, x20, x30, locals(tx: u8[80], rx: u8[32]), align 16
        mov w19, w0
        mov w20, w2
        cmp w20, 64
        b.hi .zero

        add w3, w20, 3
        and w3, w3, -4
        add w4, w3, 8
        lsr w5, w4, 2
        add x6, sp, frame.tx
        mov w7, x11p.X11_REQ_INTERN_ATOM
        strb w7, [x6, 0]
        strb wzr, [x6, 1]
        strh w5, [x6, 2]
        strh w20, [x6, 4]
        strh wzr, [x6, 6]

        mov w7, 0
    .cp:
        cmp w7, w20
        b.hs .pad
        ldrb w8, [x1, x7]
        add x9, x6, 8
        strb w8, [x9, x7]
        add w7, w7, 1
        b .cp
    .pad:
        cmp w7, w3
        b.hs .send
        add x9, x6, 8
        strb wzr, [x9, x7]
        add w7, w7, 1
        b .pad
    .send:
        mov w0, w19
        add x1, sp, frame.tx
        mov w2, w4
        bl linux.write_all
        cmp x0, 0
        b.lt .zero

    .rd_lp:
        mov w0, w19
        add x1, sp, frame.rx
        mov w2, 32
        bl x11_read_exact
        cbnz x0, .zero
        add x6, sp, frame.rx
        ldrb w7, [x6, 0]
        cmp w7, 1
        b.eq .got_reply
        cbz w7, .zero
        b .rd_lp
    .got_reply:
        ldr w0, [x6, 8]
        b .done
    .zero:
        mov x0, 0
    .done:
    end
    ret

// x11_load_xauth(x0=envp, x1=disp_num_cstr, w2=disp_num_len, x3=out_cookie16) -> x0=16 / 0
align 4
x11_load_xauth:
    frame save x19, x20, x21, x22, x23, x24, x25, x26, x27, x30, locals(path: u8[256], disp_ptr: u64, disp_len: u32, fd: i32, num_ok: u32, name_ok: u32, need: u32, skip: u32, stage: u32, _p0: u32, buf: u8[2048]), align 16
        mov x19, x0                 // envp
        str x1, [sp, frame.disp_ptr]
        str w2, [sp, frame.disp_len]
        mov x20, x3                 // out_cookie16
        mov w4, -1
        str w4, [sp, frame.fd]

        mov x0, x19
        adr x1, _a64_s_env_xauth
        bl x11_env_lookup
        cbnz x0, .open_path

        mov x0, x19
        adr x1, _a64_s_env_home
        bl x11_env_lookup
        cbz x0, .none
        add x4, sp, frame.path
        mov w5, 0
    .cp_home:
        ldrb w6, [x0, x5]
        cbz w6, .add_xa
        cmp w5, 230
        b.hs .none
        strb w6, [x4, x5]
        add w5, w5, 1
        b .cp_home
    .add_xa:
        adr x1, _a64_s_dot_xauth
        mov w6, 0
    .cp_xa:
        ldrb w7, [x1, x6]
        strb w7, [x4, x5]
        add w5, w5, 1
        add w6, w6, 1
        cbnz w7, .cp_xa
        add x0, sp, frame.path

    .open_path:
        mov x1, x0
        mov x0, sys.AT_FDCWD
        movi w2, sys.O_RDONLY | sys.O_CLOEXEC
        mov w3, 0
        bl linux.openat
        cmp x0, 0
        b.lt .none
        str w0, [sp, frame.fd]

        // Streaming state: w21=pos, w22=avail, x23=&buf[0]
        mov w21, 0
        mov w22, 0
        add x23, sp, frame.buf

    .st0:
        str wzr, [sp, frame.stage]
        mov w4, 4
        str w4, [sp, frame.need]
        b .ensure

    .do_st0:
        add x4, x23, x21
        ldrb w5, [x4, 2]
        ldrb w6, [x4, 3]
        orr w5, w6, w5, lsl 8
        add w21, w21, 4
        str w5, [sp, frame.skip]
        mov w4, 1
        str w4, [sp, frame.stage]
        b .do_skip

    .st1:
        mov w4, 1
        str w4, [sp, frame.stage]
        mov w4, 2
        str w4, [sp, frame.need]
        b .ensure

    .do_st1:
        add x4, x23, x21
        ldrb w5, [x4, 0]
        ldrb w6, [x4, 1]
        orr w5, w6, w5, lsl 8       // nlen
        add w21, w21, 2
        cbz w5, .n_wild
        ldr w6, [sp, frame.disp_len]
        cmp w5, w6
        b.ne .n_skip
        cmp w5, 16
        b.hi .n_skip
        str w5, [sp, frame.need]
        mov w4, 4
        str w4, [sp, frame.stage]
        b .ensure
    .n_wild:
        mov w4, 1
        str w4, [sp, frame.num_ok]
        b .st2
    .n_skip:
        str wzr, [sp, frame.num_ok]
        str w5, [sp, frame.skip]
        mov w4, 2
        str w4, [sp, frame.stage]
        b .do_skip

    .do_st4:
        add x0, x23, x21
        ldr x1, [sp, frame.disp_ptr]
        ldr w2, [sp, frame.need]
        bl mem.eq
        str w0, [sp, frame.num_ok]
        ldr w4, [sp, frame.need]
        add w21, w21, w4

    .st2:
        mov w4, 2
        str w4, [sp, frame.stage]
        mov w4, 2
        str w4, [sp, frame.need]
        b .ensure

    .do_st2:
        add x4, x23, x21
        ldrb w5, [x4, 0]
        ldrb w6, [x4, 1]
        orr w5, w6, w5, lsl 8       // mlen
        add w21, w21, 2
        ldr w6, [sp, frame.num_ok]
        cbz w6, .m_skip
        cmp w5, 18
        b.ne .m_skip
        mov w4, 18
        str w4, [sp, frame.need]
        mov w4, 5
        str w4, [sp, frame.stage]
        b .ensure
    .m_skip:
        str wzr, [sp, frame.name_ok]
        str w5, [sp, frame.skip]
        mov w4, 3
        str w4, [sp, frame.stage]
        b .do_skip

    .do_st5:
        add x0, x23, x21
        adr x1, _a64_s_mit
        mov w2, 18
        bl mem.eq
        str w0, [sp, frame.name_ok]
        add w21, w21, 18

    .st3:
        mov w4, 3
        str w4, [sp, frame.stage]
        mov w4, 2
        str w4, [sp, frame.need]
        b .ensure

    .do_st3:
        add x4, x23, x21
        ldrb w5, [x4, 0]
        ldrb w6, [x4, 1]
        orr w5, w6, w5, lsl 8       // dlen
        add w21, w21, 2
        ldr w6, [sp, frame.name_ok]
        cbz w6, .d_skip
        cmp w5, 16
        b.ne .d_skip
        mov w4, 16
        str w4, [sp, frame.need]
        mov w4, 6
        str w4, [sp, frame.stage]
        b .ensure
    .d_skip:
        str w5, [sp, frame.skip]
        str wzr, [sp, frame.stage]
        b .do_skip

    .do_st6:
        add x4, x23, x21
        ldr x5, [x4, 0]
        str x5, [x20, 0]
        ldr x5, [x4, 8]
        str x5, [x20, 8]
        ldr w0, [sp, frame.fd]
        bl linux.close
        mov x0, 16
        b .done

    .ensure:
        sub w4, w22, w21
        ldr w5, [sp, frame.need]
        cmp w4, w5
        b.hs .dispatch_stage
        mov w6, 0
    .comp_lp:
        cmp w6, w4
        b.hs .comp_done
        add w7, w21, w6
        ldrb w8, [x23, x7]
        strb w8, [x23, x6]
        add w6, w6, 1
        b .comp_lp
    .comp_done:
        mov w21, 0
        mov w22, w4
    .refill_lp:
        ldr w5, [sp, frame.need]
        cmp w22, w5
        b.hs .dispatch_stage
        ldr w0, [sp, frame.fd]
        add x1, x23, x22
        mov w2, 2048
        sub w2, w2, w22
        bl linux.read
        cmp x0, 0
        b.gt .refill_add
        b.eq .close_none
        cmn x0, sys.EINTR
        b.eq .refill_lp
        b .close_none
    .refill_add:
        add w22, w22, w0
        b .refill_lp

    .do_skip:
        ldr w24, [sp, frame.skip]
    .skip_lp:
        cbz w24, .skip_done
        sub w4, w22, w21
        cbz w4, .skip_refill
        cmp w4, w24
        b.ls .skip_take
        mov w4, w24
    .skip_take:
        add w21, w21, w4
        sub w24, w24, w4
        b .skip_lp
    .skip_refill:
        mov w21, 0
        mov w22, 0
        ldr w0, [sp, frame.fd]
        mov x1, x23
        mov w2, 2048
        bl linux.read
        cmp x0, 0
        b.gt .skip_got
        b.eq .close_none
        cmn x0, sys.EINTR
        b.eq .skip_refill
        b .close_none
    .skip_got:
        mov w22, w0
        b .skip_lp
    .skip_done:
        ldr w4, [sp, frame.stage]
        cbz w4, .st0
        cmp w4, 1
        b.eq .st1
        cmp w4, 2
        b.eq .st2
        b .st3

    .dispatch_stage:
        ldr w4, [sp, frame.stage]
        cbz w4, .do_st0
        cmp w4, 1
        b.eq .do_st1
        cmp w4, 2
        b.eq .do_st2
        cmp w4, 3
        b.eq .do_st3
        cmp w4, 4
        b.eq .do_st4
        cmp w4, 5
        b.eq .do_st5
        b .do_st6

    .close_none:
        ldr w0, [sp, frame.fd]
        cmp w0, 0
        b.lt .none
        bl linux.close
    .none:
        mov x0, 0
    .done:
    end
    ret

// _x11_handshake(x0=X11Window*, x1=title_cstr, x2=cookie_ptr, w3=cookie_len) -> x0=0 ok / -err
align 4
_x11_handshake:
    frame save x19, x20, x21, x22, x23, x24, x25, x26, x30, locals(tx: u8[256], title: u64, cookie_ptr: u64, cookie_len: u32, setup_end: u32), align 16
        mov x19, x0                 // X11Window*
        str x1, [sp, frame.title]
        str x2, [sp, frame.cookie_ptr]
        str w3, [sp, frame.cookie_len]
        ldr w20, [x19, X11Window.width]
        ldr w21, [x19, X11Window.height]
        add x23, sp, frame.tx
        add x24, x19, X11Window.strip_buf // 14688B scratch buffer inside X11Window for Setup Reply

        // 1. Send X11 Connection Setup
        mov x0, x23
        mov w1, 64
        bl mem.zero
        mov w4, 'l'
        strb w4, [x23, 0]
        mov w4, 11
        strh w4, [x23, 2]
        strh wzr, [x23, 4]
        mov w2, 12
        ldr w4, [sp, frame.cookie_len]
        cmp w4, 16
        b.ne .send_setup
        ldr x5, [sp, frame.cookie_ptr]
        cbz x5, .send_setup
        mov w4, 18
        strh w4, [x23, 6]
        mov w4, 16
        strh w4, [x23, 8]
        add x0, x23, 12
        adr x1, _a64_s_mit
        mov w2, 18
        bl mem.copy
        ldr x5, [sp, frame.cookie_ptr]
        ldr x4, [x5, 0]
        str x4, [x23, 32]
        ldr x4, [x5, 8]
        str x4, [x23, 40]
        mov w2, 48
    .send_setup:
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close

        // 2. Read 8-byte Setup Reply header + payload
        ldr w0, [x19, X11Window.fd]
        mov x1, x24
        mov w2, 8
        bl x11_read_exact
        cbnz x0, .fail_close
        ldrb w4, [x24, 0]
        cmp w4, 1
        b.ne .fail_io
        ldrh w22, [x24, 6]
        lsl w22, w22, 2
        movi w4, 12280
        cmp w22, w4
        b.hi .fail_io
        add w4, w22, 8
        str w4, [sp, frame.setup_end]
        ldr w0, [x19, X11Window.fd]
        add x1, x24, 8
        mov w2, w22
        bl x11_read_exact
        cbnz x0, .fail_close

        // 3. Parse resource_id_base (+12), vendor_len (+24), num_formats (+29)
        ldr w4, [x24, 12]
        add w5, w4, 1
        str w5, [x19, X11Window.wid]
        add w5, w4, 2
        str w5, [x19, X11Window.gc]
        add w25, w4, 3              // candidate colormap XID

        ldrh w4, [x24, 24]
        add w4, w4, 3
        and w4, w4, -4
        ldrb w5, [x24, 29]
        lsl w5, w5, 3
        add w4, w4, w5
        add w4, w4, 40              // first SCREEN offset
        add w5, w4, 40
        ldr w6, [sp, frame.setup_end]
        cmp w5, w6
        b.hi .fail_io
        add x7, x24, x4
        ldr w5, [x7, 0]
        str w5, [x19, X11Window.root_win]
        ldr w5, [x7, 32]
        str w5, [x19, X11Window.root_visual]
        str w5, [x19, X11Window.visual]
        ldrb w5, [x7, 38]
        str w5, [x19, X11Window.root_depth]
        str w5, [x19, X11Window.depth]

        // 3b. Optional 32-bit TrueColor ARGB visual scan when WIN_CFG_ALPHA is set
        ldr w5, [x19, X11Window.cfg_flags]
        tst w5, wl.WIN_CFG_ALPHA
        b.eq .create_win
        ldrb w8, [x7, 39]           // allowed_depths_len
        add w9, w4, 40              // cur offset
        ldr w10, [sp, frame.setup_end]
    .depth_lp:
        cbz w8, .create_win
        add w4, w9, 8
        cmp w4, w10
        b.hi .create_win
        add x5, x24, x9
        ldrb w6, [x5, 0]            // depth
        ldrh w7, [x5, 2]            // visuals_len
        add w9, w9, 8
        add w4, w7, w7, lsl 1
        lsl w4, w4, 3               // visuals_len * 24
        add w1, w9, w4
        cmp w1, w10
        b.hi .create_win
        cmp w6, 32
        b.ne .next_depth
        mov w2, 0
    .vis_lp:
        cmp w2, w7
        b.hs .next_depth
        add w3, w2, w2, lsl 1
        lsl w3, w3, 3
        add w3, w3, w9
        add x5, x24, x3
        ldrb w4, [x5, 4]
        cmp w4, x11p.X11_VISUAL_TRUE_COLOR
        b.ne .vis_nx
        ldr w4, [x5, 8]
        movi w0, 0x00ff0000
        cmp w4, w0
        b.ne .vis_nx
        ldr w4, [x5, 12]
        movi w0, 0x0000ff00
        cmp w4, w0
        b.ne .vis_nx
        ldr w4, [x5, 16]
        movi w0, 0x000000ff
        cmp w4, w0
        b.ne .vis_nx
        ldr w4, [x5, 0]
        str w4, [x19, X11Window.visual]
        mov w4, 32
        str w4, [x19, X11Window.depth]
        str w25, [x19, X11Window.colormap]
        ldr w4, [x19, X11Window.win_state]
        orr w4, w4, wl.WIN_STATE_ALPHA
        str w4, [x19, X11Window.win_state]
        b .create_win
    .vis_nx:
        add w2, w2, 1
        b .vis_lp
    .next_depth:
        mov w9, w1
        sub w8, w8, 1
        b .depth_lp

    .create_win:
        ldr w4, [x19, X11Window.win_state]
        tst w4, wl.WIN_STATE_ALPHA
        b.eq .cw_opaque

        // CreateColormap (16B at tx+0)
        mov w4, x11p.X11_REQ_CREATE_COLORMAP
        strb w4, [x23, 0]
        mov w4, x11p.X11_COLORMAP_ALLOC_NONE
        strb w4, [x23, 1]
        mov w4, 4
        strh w4, [x23, 2]
        ldr w4, [x19, X11Window.colormap]
        str w4, [x23, 4]
        ldr w4, [x19, X11Window.root_win]
        str w4, [x23, 8]
        ldr w4, [x19, X11Window.visual]
        str w4, [x23, 12]

        // CreateWindow (48B at tx+16)
        add x5, x23, 16
        mov w4, x11p.X11_REQ_CREATE_WINDOW
        strb w4, [x5, 0]
        mov w4, 32
        strb w4, [x5, 1]
        mov w4, 12
        strh w4, [x5, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x5, 4]
        ldr w4, [x19, X11Window.root_win]
        str w4, [x5, 8]
        strh wzr, [x5, 12]
        strh wzr, [x5, 14]
        strh w20, [x5, 16]
        strh w21, [x5, 18]
        strh wzr, [x5, 20]
        mov w4, x11p.X11_CLASS_INPUT_OUTPUT
        strh w4, [x5, 22]
        ldr w4, [x19, X11Window.visual]
        str w4, [x5, 24]
        movi w4, x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_BORDER_PIXEL | x11p.X11_CW_EVENT_MASK | x11p.X11_CW_COLORMAP
        str w4, [x5, 28]
        str wzr, [x5, 32]
        str wzr, [x5, 36]
        movi w4, x11p.X11_DEFAULT_EVENT_MASK
        str w4, [x5, 40]
        ldr w4, [x19, X11Window.colormap]
        str w4, [x5, 44]

        // CreateGC (16B at tx+64)
        add x5, x23, 64
        mov w4, x11p.X11_REQ_CREATE_GC
        strb w4, [x5, 0]
        strb wzr, [x5, 1]
        mov w4, 4
        strh w4, [x5, 2]
        ldr w4, [x19, X11Window.gc]
        str w4, [x5, 4]
        ldr w4, [x19, X11Window.wid]
        str w4, [x5, 8]
        str wzr, [x5, 12]
        mov w2, 80
        b .cw_send

    .cw_opaque:
        mov w4, x11p.X11_REQ_CREATE_WINDOW
        strb w4, [x23, 0]
        ldr w4, [x19, X11Window.depth]
        strb w4, [x23, 1]
        mov w4, 10
        strh w4, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        ldr w4, [x19, X11Window.root_win]
        str w4, [x23, 8]
        strh wzr, [x23, 12]
        strh wzr, [x23, 14]
        strh w20, [x23, 16]
        strh w21, [x23, 18]
        strh wzr, [x23, 20]
        mov w4, x11p.X11_CLASS_INPUT_OUTPUT
        strh w4, [x23, 22]
        ldr w4, [x19, X11Window.visual]
        str w4, [x23, 24]
        movi w4, x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_EVENT_MASK
        str w4, [x23, 28]
        movi w4, 0x0010141e
        str w4, [x23, 32]
        movi w4, x11p.X11_DEFAULT_EVENT_MASK
        str w4, [x23, 36]

        add x5, x23, 40
        mov w4, x11p.X11_REQ_CREATE_GC
        strb w4, [x5, 0]
        strb wzr, [x5, 1]
        mov w4, 4
        strh w4, [x5, 2]
        ldr w4, [x19, X11Window.gc]
        str w4, [x5, 4]
        ldr w4, [x19, X11Window.wid]
        str w4, [x5, 8]
        str wzr, [x5, 12]
        mov w2, 56

    .cw_send:
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close

        // 5. ChangeProperty WM_CLASS
        ldr x1, [x19, X11Window.app_id_ptr]
        cbnz x1, .got_cls
        adr x1, _a64_s_wm_class
    .got_cls:
        mov w22, 0
    .clen:
        ldrb w4, [x1, x22]
        cbz w4, .got_clen
        add w22, w22, 1
        cmp w22, 56
        b.lo .clen
    .got_clen:
        add w5, w22, 1
        add w6, w5, w5              // total payload = 2 * (len + 1)
        add w7, w6, 3
        and w7, w7, -4
        add w2, w7, 24
        lsr w8, w2, 2
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x23, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x23, 1]
        strh w8, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        mov w4, x11p.X11_ATOM_WM_CLASS
        str w4, [x23, 8]
        mov w4, x11p.X11_ATOM_STRING
        str w4, [x23, 12]
        mov w4, 8
        strb w4, [x23, 16]
        strb wzr, [x23, 17]
        strh wzr, [x23, 18]
        str w6, [x23, 20]
        add x9, x23, 24
        mov w8, 0
    .ccp:
        cmp w8, w22
        b.hs .cnul
        ldrb w4, [x1, x8]
        strb w4, [x9, x8]
        add w10, w8, w5
        strb w4, [x9, x10]
        add w8, w8, 1
        b .ccp
    .cnul:
        strb wzr, [x9, x22]
        add w10, w22, w5
        strb wzr, [x9, x10]
        mov w8, w6
    .cpad:
        cmp w8, w7
        b.hs .csend
        strb wzr, [x9, x8]
        add w8, w8, 1
        b .cpad
    .csend:
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close

        // 6. Optional ChangeProperty WM_NAME
        ldr x1, [sp, frame.title]
        cbz x1, .do_atoms
        mov w22, 0
    .tlen:
        ldrb w4, [x1, x22]
        cbz w4, .got_tlen
        add w22, w22, 1
        cmp w22, 120
        b.lo .tlen
    .got_tlen:
        cbz w22, .do_atoms
        add w7, w22, 3
        and w7, w7, -4
        add w2, w7, 24
        lsr w8, w2, 2
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x23, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x23, 1]
        strh w8, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        mov w4, x11p.X11_ATOM_WM_NAME
        str w4, [x23, 8]
        mov w4, x11p.X11_ATOM_STRING
        str w4, [x23, 12]
        mov w4, 8
        strb w4, [x23, 16]
        strb wzr, [x23, 17]
        strh wzr, [x23, 18]
        str w22, [x23, 20]
        add x9, x23, 24
        mov w8, 0
    .tcp:
        cmp w8, w22
        b.hs .tpad
        ldrb w4, [x1, x8]
        strb w4, [x9, x8]
        add w8, w8, 1
        b .tcp
    .tpad:
        cmp w8, w7
        b.hs .tsend
        strb wzr, [x9, x8]
        add w8, w8, 1
        b .tpad
    .tsend:
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close

    .do_atoms:
        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_wm_proto
        mov w2, 12
        bl x11_intern_atom
        str w0, [x19, X11Window.wm_proto]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_wm_del
        mov w2, 16
        bl x11_intern_atom
        str w0, [x19, X11Window.wm_delete]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_wtype
        mov w2, 19
        bl x11_intern_atom
        mov w22, w0
        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_wnorm
        mov w2, 26
        bl x11_intern_atom
        cbz w22, .intern_ewmh
        cbz w0, .intern_ewmh
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x23, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x23, 1]
        mov w4, 7
        strh w4, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        str w22, [x23, 8]
        mov w4, x11p.X11_ATOM_ATOM
        str w4, [x23, 12]
        mov w4, 32
        strb w4, [x23, 16]
        strb wzr, [x23, 17]
        strh wzr, [x23, 18]
        mov w4, 1
        str w4, [x23, 20]
        str w0, [x23, 24]
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        mov w2, 28
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close

    .intern_ewmh:
        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_mr
        mov w2, 18
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_net_wm_moveresize]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_state
        mov w2, 13
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_net_wm_state]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_max_v
        mov w2, 28
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_net_wm_state_max_v]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_max_h
        mov w2, 28
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_net_wm_state_max_h]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_net_fs
        mov w2, 24
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_net_wm_state_fs]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_wm_chg
        mov w2, 15
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_wm_change_state]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_motif
        mov w2, 15
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_motif_wm_hints]

        ldr w0, [x19, X11Window.fd]
        adr x1, _a64_s_kde_blur
        mov w2, 30
        bl x11_intern_atom
        str w0, [x19, X11Window.atom_kde_blur]

        // 7b. CSD
        ldr w4, [x19, X11Window.cfg_flags]
        tst w4, wl.WIN_CFG_CSD
        b.eq .chk_blur
        ldr w5, [x19, X11Window.atom_motif_wm_hints]
        cbz w5, .chk_blur
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x23, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x23, 1]
        mov w4, 11
        strh w4, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        str w5, [x23, 8]
        str w5, [x23, 12]
        mov w4, 32
        strb w4, [x23, 16]
        strb wzr, [x23, 17]
        strh wzr, [x23, 18]
        mov w4, 5
        str w4, [x23, 20]
        mov w4, x11p.X11_MWM_HINTS_DECORATIONS
        str w4, [x23, 24]
        str wzr, [x23, 28]
        str wzr, [x23, 32]
        str wzr, [x23, 36]
        str wzr, [x23, 40]
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        mov w2, 44
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close
        ldr w4, [x19, X11Window.win_state]
        orr w4, w4, wl.WIN_STATE_CSD
        str w4, [x19, X11Window.win_state]

    .chk_blur:
        ldr w4, [x19, X11Window.cfg_flags]
        tst w4, wl.WIN_CFG_BLUR
        b.eq .do_map
        ldr w5, [x19, X11Window.atom_kde_blur]
        cbz w5, .do_map
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x23, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x23, 1]
        mov w4, 6
        strh w4, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        str w5, [x23, 8]
        mov w4, x11p.X11_ATOM_CARDINAL
        str w4, [x23, 12]
        mov w4, 32
        strb w4, [x23, 16]
        strb wzr, [x23, 17]
        strh wzr, [x23, 18]
        str wzr, [x23, 20]
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        mov w2, 24
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close
        ldr w4, [x19, X11Window.win_state]
        orr w4, w4, wl.WIN_STATE_BLUR
        str w4, [x19, X11Window.win_state]

    .do_map:
        mov w2, 0
        ldr w5, [x19, X11Window.wm_proto]
        cbz w5, .map_win
        ldr w6, [x19, X11Window.wm_delete]
        cbz w6, .map_win
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x23, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x23, 1]
        mov w4, 7
        strh w4, [x23, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x23, 4]
        str w5, [x23, 8]
        mov w4, x11p.X11_ATOM_ATOM
        str w4, [x23, 12]
        mov w4, 32
        strb w4, [x23, 16]
        strb wzr, [x23, 17]
        strh wzr, [x23, 18]
        mov w4, 1
        str w4, [x23, 20]
        str w6, [x23, 24]
        mov w2, 28
    .map_win:
        add x5, x23, x2
        mov w4, x11p.X11_REQ_MAP_WINDOW
        strb w4, [x5, 0]
        strb wzr, [x5, 1]
        mov w4, 2
        strh w4, [x5, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x5, 4]
        add w2, w2, 8
        ldr w0, [x19, X11Window.fd]
        mov x1, x23
        bl linux.write_all
        cmp x0, 0
        b.lt .fail_close

        mov x0, 0
        b .done

    .fail_io:
        mov x0, -sys.EIO
    .fail_close:
        mov x22, x0
        mov x0, x19
        bl x11_close
        mov x0, x22
    .done:
    end
    ret

// x11_open_fd(x0=X11Window*, w1=fd, w2=w, w3=h, x4=title_cstr, x5=input_ptr) -> x0=0 ok / -err
align 4
x11_open_fd:
    frame save x19, x20, x21, x22, x23, x24, x30, locals(app_id: u64, cfg: u32, fd: i32), align 16
        cbz x0, .bad
        cmp w1, 0
        b.lt .bad
        cbz w2, .bad
        cbz w3, .bad
        mov x19, x0
        str w1, [sp, frame.fd]
        mov w20, w2
        mov w21, w3
        mov x22, x4
        mov x23, x5
        ldr x6, [x19, X11Window.app_id_ptr]
        str x6, [sp, frame.app_id]
        ldr w6, [x19, X11Window.cfg_flags]
        str w6, [sp, frame.cfg]

        mov x0, x19
        movi w1, X11Window.SIZE
        bl mem.zero
        ldr x6, [sp, frame.app_id]
        str x6, [x19, X11Window.app_id_ptr]
        ldr w6, [sp, frame.cfg]
        str w6, [x19, X11Window.cfg_flags]
        ldr w6, [sp, frame.fd]
        str w6, [x19, X11Window.fd]
        str x23, [x19, X11Window.input_ptr]
        str w20, [x19, X11Window.width]
        str w21, [x19, X11Window.height]
        mov w6, 1
        str w6, [x19, X11Window.last_btn]
        cbz x23, .hs
        mov x0, x23
        mov w1, wl.LinuxInput.SIZE
        bl mem.zero
        str w20, [x23, wl.LinuxInput.client_w]
        str w21, [x23, wl.LinuxInput.client_h]
    .hs:
        mov x0, x19
        mov x1, x22
        mov x2, 0
        mov w3, 0
        bl _x11_handshake
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// x11_open(x0=X11Window*, x1=LinuxInput*, x2=envp, w3=width, w4=height, x5=title_cstr) -> x0=0 ok / -err
align 4
x11_open:
    frame save x19, x20, x21, x22, x23, x24, x30, locals(sa: sys.SockAddrUn, cookie: u8[16], disp_num: u8[16], title: u64, app_id: u64, cfg: u32, _p0: u32), align 16
        cbz x0, .bad
        cbz x2, .bad
        cbz w3, .bad
        cbz w4, .bad
        mov x19, x0
        mov x20, x1
        mov x21, x2
        mov w22, w3
        mov w23, w4
        str x5, [sp, frame.title]
        ldr x6, [x19, X11Window.app_id_ptr]
        str x6, [sp, frame.app_id]
        ldr w6, [x19, X11Window.cfg_flags]
        str w6, [sp, frame.cfg]

        mov x0, x19
        movi w1, X11Window.SIZE
        bl mem.zero
        ldr x6, [sp, frame.app_id]
        str x6, [x19, X11Window.app_id_ptr]
        ldr w6, [sp, frame.cfg]
        str w6, [x19, X11Window.cfg_flags]
        mov w6, -1
        str w6, [x19, X11Window.fd]
        str x20, [x19, X11Window.input_ptr]
        str w22, [x19, X11Window.width]
        str w23, [x19, X11Window.height]
        mov w6, 1
        str w6, [x19, X11Window.last_btn]
        cbz x20, .no_inp_z
        mov x0, x20
        mov w1, wl.LinuxInput.SIZE
        bl mem.zero
        str w22, [x20, wl.LinuxInput.client_w]
        str w23, [x20, wl.LinuxInput.client_h]
    .no_inp_z:

        // 1. Parse DISPLAY from envp
        mov x0, x21
        adr x1, _a64_s_env_disp
        bl x11_env_lookup
        cbz x0, .no_disp
    .find_colon:
        ldrb w4, [x0]
        cbz w4, .no_disp
        add x0, x0, 1
        cmp w4, ':'
        b.ne .find_colon
        add x5, sp, frame.disp_num
        mov w24, 0
    .cp_num:
        ldrb w4, [x0, x24]
        cmp w4, '0'
        b.lo .got_num
        cmp w4, '9'
        b.hi .got_num
        cmp w24, 10
        b.hs .got_num
        strb w4, [x5, x24]
        add w24, w24, 1
        b .cp_num
    .got_num:
        cbz w24, .no_disp
        strb wzr, [x5, x24]

        // 2. Connect AF_UNIX /tmp/.X11-unix/X<disp_num>
        add x0, sp, frame.sa
        mov w1, sys.SockAddrUn.SIZE
        bl mem.zero
        mov w4, sys.AF_UNIX
        strh w4, [sp, frame.sa + sys.SockAddrUn.sun_family]
        add x0, sp, frame.sa + sys.SockAddrUn.sun_path
        adr x1, _a64_s_x11_pfx
        mov w2, 16
        bl mem.copy
        add x0, sp, frame.sa + sys.SockAddrUn.sun_path + 16
        add x1, sp, frame.disp_num
        mov w2, w24
        bl mem.copy
        add x5, sp, frame.sa + sys.SockAddrUn.sun_path + 16
        strb wzr, [x5, x24]

        mov w0, sys.AF_UNIX
        movi w1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        mov w2, 0
        bl linux.socket
        cmp x0, 0
        b.lt .done
        str w0, [x19, X11Window.fd]

        add x1, sp, frame.sa
        add w2, w24, 19
        bl linux.connect
        cmp x0, 0
        b.lt .fail_close

        // 3. Load optional MIT-MAGIC-COOKIE-1 and run shared handshake
        mov x0, x21
        add x1, sp, frame.disp_num
        mov w2, w24
        add x3, sp, frame.cookie
        bl x11_load_xauth

        mov w3, w0
        mov x0, x19
        ldr x1, [sp, frame.title]
        add x2, sp, frame.cookie
        bl _x11_handshake
        b .done

    .fail_close:
        mov x20, x0
        mov x0, x19
        bl x11_close
        mov x0, x20
        b .done
    .no_disp:
        mov x0, -sys.ENOENT
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// x11_pump(x0=X11Window*, w1=timeout_ms) -> x0=0 ok / -err
align 4
x11_pump:
    b x11_poll

// x11_poll(x0=X11Window*, w1=timeout_ms) -> x0=0 ok / -err
align 4
x11_poll:
    frame save x19, x20, x30, locals(pfd: sys.PollFd), align 16
        cbz x0, .bad
        mov x19, x0
        mov w20, w1
        ldr w4, [x19, X11Window.fd]
        cmp w4, 0
        b.lt .bad

    .poll_once:
        ldr w4, [x19, X11Window.fd]
        str w4, [sp, frame.pfd + sys.PollFd.fd]
        mov w4, sys.POLLIN
        strh w4, [sp, frame.pfd + sys.PollFd.events]
        strh wzr, [sp, frame.pfd + sys.PollFd.revents]
        add x0, sp, frame.pfd
        mov w1, 1
        mov w2, w20
        bl linux.poll
        cmp x0, 0
        b.lt .poll_err
        b.eq .ok
        ldrh w4, [sp, frame.pfd + sys.PollFd.revents]
        tst w4, sys.POLLERR | sys.POLLHUP
        b.ne .hup

        ldr w4, [x19, X11Window.rx_len]
        mov w2, 32
        sub w2, w2, w4
        add x1, x19, X11Window.rx_ev
        add x1, x1, x4
        ldr w0, [x19, X11Window.fd]
        bl linux.read
        cmp x0, 0
        b.lt .rd_err
        b.eq .hup
        ldr w4, [x19, X11Window.rx_len]
        add w4, w4, w0
        cmp w4, 32
        b.lo .partial
        str wzr, [x19, X11Window.rx_len]

        mov x0, x19
        add x1, x19, X11Window.rx_ev
        bl _x11_dispatch_ev

    .drain_more:
        mov w20, 0
        b .poll_once
    .partial:
        str w4, [x19, X11Window.rx_len]
    .ok:
        mov x0, 0
        b .done
    .rd_err:
        cmn x0, sys.EINTR
        b.eq .drain_more
        cmn x0, sys.EAGAIN
        b.eq .ok
        b .done
    .poll_err:
        cmn x0, sys.EINTR
        b.eq .ok
        b .done
    .hup:
        ldr x4, [x19, X11Window.input_ptr]
        cbz x4, .hup_ret
        mov w5, 1
        str w5, [x4, wl.LinuxInput.quit_req]
    .hup_ret:
        mov x0, -sys.EPIPE
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// x11_op(x0=X11Window*, w1=op, x2=arg0, x3=arg1) -> x0=0 ok / -err
align 4
x11_op:
    frame save x19, x20, x21, x22, x30, locals(tx: u8[160]), align 16
        cbz x0, .bad
        mov x19, x0
        ldr w4, [x19, X11Window.fd]
        cmp w4, 0
        b.lt .bad
        mov x20, x2                 // arg0
        mov x21, x3                 // arg1
        add x22, sp, frame.tx

        cmp w1, wl.WIN_OP_MOVE
        b.eq .op_move
        cmp w1, wl.WIN_OP_RESIZE
        b.eq .op_resize
        cmp w1, wl.WIN_OP_MINIMIZE
        b.eq .op_min
        cmp w1, wl.WIN_OP_MAXIMIZE
        b.eq .op_max
        cmp w1, wl.WIN_OP_FULLSCREEN
        b.eq .op_fs
        cmp w1, wl.WIN_OP_SET_BLUR
        b.eq .op_blur
        cmp w1, wl.WIN_OP_SET_TITLE
        b.eq .op_title
        b .ok

    .op_move:
        ldr w5, [x19, X11Window.atom_net_wm_moveresize]
        cbz w5, .ok
        mov w6, x11p.X11_NET_WM_MOVERESIZE_MOVE
        b .do_moveresize

    .op_resize:
        ldr w5, [x19, X11Window.atom_net_wm_moveresize]
        cbz w5, .ok
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP_LEFT
        b.eq .ed0
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP
        b.eq .ed1
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP_RIGHT
        b.eq .ed2
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_RIGHT
        b.eq .ed3
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_RIGHT
        b.eq .ed4
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM
        b.eq .ed5
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_LEFT
        b.eq .ed6
        cmp w20, wl.XDG_TOPLEVEL_RESIZE_EDGE_LEFT
        b.eq .ed7
        b .ok
    .ed0:
        mov w6, 0
        b .do_moveresize
    .ed1:
        mov w6, 1
        b .do_moveresize
    .ed2:
        mov w6, 2
        b .do_moveresize
    .ed3:
        mov w6, 3
        b .do_moveresize
    .ed4:
        mov w6, 4
        b .do_moveresize
    .ed5:
        mov w6, 5
        b .do_moveresize
    .ed6:
        mov w6, 6
        b .do_moveresize
    .ed7:
        mov w6, 7
    .do_moveresize:
        mov w4, x11p.X11_REQ_UNGRAB_POINTER
        strb w4, [x22, 0]
        strb wzr, [x22, 1]
        mov w4, 2
        strh w4, [x22, 2]
        str wzr, [x22, 4]

        add x7, x22, 8
        mov w4, x11p.X11_REQ_SEND_EVENT
        strb w4, [x7, 0]
        strb wzr, [x7, 1]
        mov w4, 11
        strh w4, [x7, 2]
        ldr w4, [x19, X11Window.root_win]
        str w4, [x7, 4]
        movi w4, x11p.X11_EV_SUBSTRUCTURE_REDIRECT_MASK | x11p.X11_EV_SUBSTRUCTURE_NOTIFY_MASK
        str w4, [x7, 8]
        mov w4, x11p.X11_EVENT_CLIENT_MESSAGE
        strb w4, [x7, 12]
        mov w4, 32
        strb w4, [x7, 13]
        strh wzr, [x7, 14]
        ldr w4, [x19, X11Window.wid]
        str w4, [x7, 16]
        str w5, [x7, 20]
        ldr w4, [x19, X11Window.last_root_x]
        str w4, [x7, 24]
        ldr w4, [x19, X11Window.last_root_y]
        str w4, [x7, 28]
        str w6, [x7, 32]
        ldr w4, [x19, X11Window.last_btn]
        str w4, [x7, 36]
        mov w4, 1
        str w4, [x7, 40]
        mov w2, 52
        b .send_tx

    .op_min:
        ldr w5, [x19, X11Window.atom_wm_change_state]
        cbz w5, .ok
        mov w4, x11p.X11_ICONIC_STATE
        str w4, [x22, 24]
        str wzr, [x22, 28]
        str wzr, [x22, 32]
        str wzr, [x22, 36]
        str wzr, [x22, 40]
        b .build_send_ev

    .op_max:
        ldr w5, [x19, X11Window.atom_net_wm_state]
        cbz w5, .ok
        ldr w4, [x19, X11Window.win_state]
        cbz w20, .max_clr
        cmp w20, 1
        b.eq .max_set
        eor w4, w4, wl.WIN_STATE_MAXIMIZED
        b .max_st
    .max_clr:
        bic w4, w4, wl.WIN_STATE_MAXIMIZED
        b .max_st
    .max_set:
        orr w4, w4, wl.WIN_STATE_MAXIMIZED
    .max_st:
        str w4, [x19, X11Window.win_state]
        str w20, [x22, 24]
        ldr w4, [x19, X11Window.atom_net_wm_state_max_v]
        str w4, [x22, 28]
        ldr w4, [x19, X11Window.atom_net_wm_state_max_h]
        str w4, [x22, 32]
        mov w4, 1
        str w4, [x22, 36]
        str wzr, [x22, 40]
        b .build_send_ev

    .op_fs:
        ldr w5, [x19, X11Window.atom_net_wm_state]
        cbz w5, .ok
        ldr w4, [x19, X11Window.win_state]
        cbz w20, .fs_clr
        cmp w20, 1
        b.eq .fs_set
        eor w4, w4, wl.WIN_STATE_FULLSCREEN
        b .fs_st
    .fs_clr:
        bic w4, w4, wl.WIN_STATE_FULLSCREEN
        b .fs_st
    .fs_set:
        orr w4, w4, wl.WIN_STATE_FULLSCREEN
    .fs_st:
        str w4, [x19, X11Window.win_state]
        str w20, [x22, 24]
        ldr w4, [x19, X11Window.atom_net_wm_state_fs]
        str w4, [x22, 28]
        str wzr, [x22, 32]
        mov w4, 1
        str w4, [x22, 36]
        str wzr, [x22, 40]

    .build_send_ev:
        mov w4, x11p.X11_REQ_SEND_EVENT
        strb w4, [x22, 0]
        strb wzr, [x22, 1]
        mov w4, 11
        strh w4, [x22, 2]
        ldr w4, [x19, X11Window.root_win]
        str w4, [x22, 4]
        movi w4, x11p.X11_EV_SUBSTRUCTURE_REDIRECT_MASK | x11p.X11_EV_SUBSTRUCTURE_NOTIFY_MASK
        str w4, [x22, 8]
        mov w4, x11p.X11_EVENT_CLIENT_MESSAGE
        strb w4, [x22, 12]
        mov w4, 32
        strb w4, [x22, 13]
        strh wzr, [x22, 14]
        ldr w4, [x19, X11Window.wid]
        str w4, [x22, 16]
        str w5, [x22, 20]
        mov w2, 44
        b .send_tx

    .op_blur:
        ldr w5, [x19, X11Window.atom_kde_blur]
        cbz w5, .ok
        cbz x20, .blur_off
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x22, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x22, 1]
        mov w4, 6
        strh w4, [x22, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x22, 4]
        str w5, [x22, 8]
        mov w4, x11p.X11_ATOM_CARDINAL
        str w4, [x22, 12]
        mov w4, 32
        strb w4, [x22, 16]
        strb wzr, [x22, 17]
        strh wzr, [x22, 18]
        str wzr, [x22, 20]
        ldr w4, [x19, X11Window.win_state]
        orr w4, w4, wl.WIN_STATE_BLUR
        str w4, [x19, X11Window.win_state]
        mov w2, 24
        b .send_tx
    .blur_off:
        mov w4, x11p.X11_REQ_DELETE_PROPERTY
        strb w4, [x22, 0]
        strb wzr, [x22, 1]
        mov w4, 3
        strh w4, [x22, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x22, 4]
        str w5, [x22, 8]
        ldr w4, [x19, X11Window.win_state]
        bic w4, w4, wl.WIN_STATE_BLUR
        str w4, [x19, X11Window.win_state]
        mov w2, 12
        b .send_tx

    .op_title:
        cbz x20, .ok
        mov w5, 0
    .tlen:
        ldrb w4, [x20, x5]
        cbz w4, .got_tlen
        add w5, w5, 1
        cmp w5, 120
        b.lo .tlen
    .got_tlen:
        add w6, w5, 3
        and w6, w6, -4
        add w2, w6, 24
        lsr w7, w2, 2
        mov w4, x11p.X11_REQ_CHANGE_PROPERTY
        strb w4, [x22, 0]
        mov w4, x11p.X11_PROP_MODE_REPLACE
        strb w4, [x22, 1]
        strh w7, [x22, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x22, 4]
        mov w4, x11p.X11_ATOM_WM_NAME
        str w4, [x22, 8]
        mov w4, x11p.X11_ATOM_STRING
        str w4, [x22, 12]
        mov w4, 8
        strb w4, [x22, 16]
        strb wzr, [x22, 17]
        strh wzr, [x22, 18]
        str w5, [x22, 20]
        add x8, x22, 24
        mov w7, 0
    .tcp:
        cmp w7, w5
        b.hs .tpad
        ldrb w4, [x20, x7]
        strb w4, [x8, x7]
        add w7, w7, 1
        b .tcp
    .tpad:
        cmp w7, w6
        b.hs .send_tx
        strb wzr, [x8, x7]
        add w7, w7, 1
        b .tpad

    .send_tx:
        ldr w0, [x19, X11Window.fd]
        mov x1, x22
        bl linux.write_all
        cmp x0, 0
        b.lt .done
    .ok:
        mov x0, 0
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// x11_present_argb32(x0=X11Window*, x1=u32* argb_pixels) -> x0=0 ok / -err
align 4
x11_present_argb32:
    b x11_present_xrgb32

// x11_present_xrgb32(x0=X11Window*, x1=u32* xrgb_pixels) -> x0=0 ok / -err
align 4
x11_present_xrgb32:
    frame save x19, x20, x21, x22, x23, x24, x25, x26, x30, locals(hdr: u8[24], sbytes: u32, rows: u32), align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        ldr w21, [x19, X11Window.width]
        ldr w22, [x19, X11Window.height]
        cbz w21, .bad
        cbz w22, .bad
        mov w23, 0                  // cur_y
        add x24, sp, frame.hdr

        lsl w4, w21, 2
        movi w5, X11_STRIP_BUF_BYTES
        cmp w4, w5
        b.hi .tile_row_lp

    .row_lp:
        cmp w23, w22
        b.hs .ok
        lsl w4, w21, 2
        movi w5, X11_STRIP_BUF_BYTES
        udiv w6, w5, w4             // rows_per_strip
        sub w7, w22, w23
        cmp w6, w7
        b.ls .have_rows
        mov w6, w7
    .have_rows:
        str w6, [sp, frame.rows]
        mul w7, w6, w4
        str w7, [sp, frame.sbytes]
        add w8, w7, 24
        lsr w8, w8, 2

        mov w4, x11p.X11_REQ_PUT_IMAGE
        strb w4, [x24, 0]
        mov w4, x11p.X11_IMAGE_ZPIXMAP
        strb w4, [x24, 1]
        strh w8, [x24, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x24, 4]
        ldr w4, [x19, X11Window.gc]
        str w4, [x24, 8]
        strh w21, [x24, 12]
        strh w6, [x24, 14]
        strh wzr, [x24, 16]
        strh w23, [x24, 18]
        strb wzr, [x24, 20]
        ldr w4, [x19, X11Window.depth]
        strb w4, [x24, 21]
        strh wzr, [x24, 22]

        ldr w0, [x19, X11Window.fd]
        mov x1, x24
        mov w2, 24
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w0, [x19, X11Window.fd]
        mov x1, x20
        ldr w2, [sp, frame.sbytes]
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w4, [sp, frame.sbytes]
        add x20, x20, x4
        ldr w4, [sp, frame.rows]
        add w23, w23, w4
        b .row_lp

    .tile_row_lp:
        cmp w23, w22
        b.hs .ok
        mov w25, 0                  // cur_x
    .tile_x_lp:
        cmp w25, w21
        b.hs .tile_next_y
        sub w26, w21, w25           // tile_w
        movi w5, X11_STRIP_BUF_PIXELS
        cmp w26, w5
        b.ls .tw_ok
        mov w26, w5
    .tw_ok:
        lsl w7, w26, 2
        str w7, [sp, frame.sbytes]
        add w8, w7, 24
        lsr w8, w8, 2

        mov w4, x11p.X11_REQ_PUT_IMAGE
        strb w4, [x24, 0]
        mov w4, x11p.X11_IMAGE_ZPIXMAP
        strb w4, [x24, 1]
        strh w8, [x24, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x24, 4]
        ldr w4, [x19, X11Window.gc]
        str w4, [x24, 8]
        strh w26, [x24, 12]
        mov w4, 1
        strh w4, [x24, 14]
        strh w25, [x24, 16]
        strh w23, [x24, 18]
        strb wzr, [x24, 20]
        ldr w4, [x19, X11Window.depth]
        strb w4, [x24, 21]
        strh wzr, [x24, 22]

        ldr w0, [x19, X11Window.fd]
        mov x1, x24
        mov w2, 24
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w0, [x19, X11Window.fd]
        mov x1, x20
        ldr w2, [sp, frame.sbytes]
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w4, [sp, frame.sbytes]
        add x20, x20, x4
        add w25, w25, w26
        b .tile_x_lp
    .tile_next_y:
        add w23, w23, 1
        b .tile_row_lp

    .ok:
        mov x0, 0
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// x11_present_rgba32(x0=X11Window*, x1=u32* rgba_pixels) -> x0=0 ok / -err
align 4
x11_present_rgba32:
    frame save x19, x20, x21, x22, x23, x24, x25, x26, x27, x30, locals(hdr: u8[24], sbytes: u32, rows: u32), align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        ldr w21, [x19, X11Window.width]
        ldr w22, [x19, X11Window.height]
        cbz w21, .bad
        cbz w22, .bad
        mov w23, 0
        add x24, sp, frame.hdr

        movi w27, 0xff000000
        ldr w4, [x19, X11Window.win_state]
        tst w4, wl.WIN_STATE_ALPHA
        b.eq .aor_done
        mov w27, 0
    .aor_done:

        lsl w4, w21, 2
        movi w5, X11_STRIP_BUF_BYTES
        cmp w4, w5
        b.hi .tile_row_lp

    .row_lp:
        cmp w23, w22
        b.hs .ok
        lsl w4, w21, 2
        movi w5, X11_STRIP_BUF_BYTES
        udiv w6, w5, w4
        sub w7, w22, w23
        cmp w6, w7
        b.ls .have_rows
        mov w6, w7
    .have_rows:
        str w6, [sp, frame.rows]
        mul w7, w6, w4
        str w7, [sp, frame.sbytes]

        lsr w8, w7, 2
        add x9, x19, X11Window.strip_buf
        mov w10, 0
    .swiz:
        cmp w10, w8
        b.hs .swiz_done
        ldr w4, [x20, x10, lsl 2]
        rev w4, w4
        ror w4, w4, 8
        orr w4, w4, w27
        str w4, [x9, x10, lsl 2]
        add w10, w10, 1
        b .swiz
    .swiz_done:
        add w8, w7, 24
        lsr w8, w8, 2
        mov w4, x11p.X11_REQ_PUT_IMAGE
        strb w4, [x24, 0]
        mov w4, x11p.X11_IMAGE_ZPIXMAP
        strb w4, [x24, 1]
        strh w8, [x24, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x24, 4]
        ldr w4, [x19, X11Window.gc]
        str w4, [x24, 8]
        strh w21, [x24, 12]
        strh w6, [x24, 14]
        strh wzr, [x24, 16]
        strh w23, [x24, 18]
        strb wzr, [x24, 20]
        ldr w4, [x19, X11Window.depth]
        strb w4, [x24, 21]
        strh wzr, [x24, 22]

        ldr w0, [x19, X11Window.fd]
        mov x1, x24
        mov w2, 24
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w0, [x19, X11Window.fd]
        add x1, x19, X11Window.strip_buf
        ldr w2, [sp, frame.sbytes]
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w4, [sp, frame.sbytes]
        add x20, x20, x4
        ldr w4, [sp, frame.rows]
        add w23, w23, w4
        b .row_lp

    .tile_row_lp:
        cmp w23, w22
        b.hs .ok
        mov w25, 0
    .tile_x_lp:
        cmp w25, w21
        b.hs .tile_next_y
        sub w26, w21, w25
        movi w5, X11_STRIP_BUF_PIXELS
        cmp w26, w5
        b.ls .tw_ok
        mov w26, w5
    .tw_ok:
        lsl w7, w26, 2
        str w7, [sp, frame.sbytes]

        add x9, x19, X11Window.strip_buf
        mov w10, 0
    .tswiz:
        cmp w10, w26
        b.hs .tswiz_done
        ldr w4, [x20, x10, lsl 2]
        rev w4, w4
        ror w4, w4, 8
        orr w4, w4, w27
        str w4, [x9, x10, lsl 2]
        add w10, w10, 1
        b .tswiz
    .tswiz_done:
        add w8, w7, 24
        lsr w8, w8, 2
        mov w4, x11p.X11_REQ_PUT_IMAGE
        strb w4, [x24, 0]
        mov w4, x11p.X11_IMAGE_ZPIXMAP
        strb w4, [x24, 1]
        strh w8, [x24, 2]
        ldr w4, [x19, X11Window.wid]
        str w4, [x24, 4]
        ldr w4, [x19, X11Window.gc]
        str w4, [x24, 8]
        strh w26, [x24, 12]
        mov w4, 1
        strh w4, [x24, 14]
        strh w25, [x24, 16]
        strh w23, [x24, 18]
        strb wzr, [x24, 20]
        ldr w4, [x19, X11Window.depth]
        strb w4, [x24, 21]
        strh wzr, [x24, 22]

        ldr w0, [x19, X11Window.fd]
        mov x1, x24
        mov w2, 24
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w0, [x19, X11Window.fd]
        add x1, x19, X11Window.strip_buf
        ldr w2, [sp, frame.sbytes]
        bl linux.write_all
        cmp x0, 0
        b.lt .done

        ldr w4, [sp, frame.sbytes]
        add x20, x20, x4
        add w25, w25, w26
        b .tile_x_lp
    .tile_next_y:
        add w23, w23, 1
        b .tile_row_lp

    .ok:
        mov x0, 0
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// x11_resize(x0=X11Window*, w1=new_w, w2=new_h) -> x0=0 ok / -err
align 4
x11_resize:
    cbz x0, .bad
    cbz w1, .bad
    cbz w2, .bad
    cmp w1, 16384
    b.hi .bad
    cmp w2, 16384
    b.hi .bad
    str w1, [x0, X11Window.width]
    str w2, [x0, X11Window.height]
    mov x0, 0
    ret
.bad:
    mov x0, -sys.EINVAL
    ret

// x11_close(x0=X11Window*) -> x0=0
align 4
x11_close:
    frame save x19, x30, align 16
        cbz x0, .done
        mov x19, x0
        ldr w0, [x19, X11Window.fd]
        cmp w0, 0
        b.lt .done
        bl linux.close
        mov w4, -1
        str w4, [x19, X11Window.fd]
    .done:
        mov x0, 0
    end
    ret

// x11_get_keyboard_mapping(x0=X11Window*, w1=first_keycode, w2=count, x3=u32* out_syms, w4=out_cap) -> x0=syms_per_keycode or -err
align 4
x11_get_keyboard_mapping:
    frame save x19, x20, x21, x22, x23, x30, locals(req: u8[8], rx: u8[32], drain: u8[256]), align 16
        cbz x0, .bad
        cbz x3, .bad
        cbz w2, .bad
        cmp w2, 255
        b.hi .bad
        mov x19, x0
        ldr w5, [x19, X11Window.fd]
        cmp w5, 0
        b.lt .bad
        mov x20, x3                 // out_syms
        mov w21, w4                 // out_cap

        add x5, sp, frame.req
        mov w6, x11p.X11_REQ_GET_KEYBOARD_MAPPING
        strb w6, [x5, 0]
        strb wzr, [x5, 1]
        mov w6, 2
        strh w6, [x5, 2]
        strb w1, [x5, 4]
        strb w2, [x5, 5]
        strh wzr, [x5, 6]

        // If a partial event was buffered in rx_ev, finish and dispatch it first
        ldr w4, [x19, X11Window.rx_len]
        cbz w4, .send_req
        mov w2, 32
        sub w2, w2, w4
        add x1, x19, X11Window.rx_ev
        add x1, x1, x4
        ldr w0, [x19, X11Window.fd]
        bl x11_read_exact
        cbnz x0, .done
        str wzr, [x19, X11Window.rx_len]
        mov x0, x19
        add x1, x19, X11Window.rx_ev
        bl _x11_dispatch_ev

    .send_req:
        ldr w0, [x19, X11Window.fd]
        add x1, sp, frame.req
        mov w2, 8
        bl linux.write_all
        cmp x0, 0
        b.lt .done

    .rd_lp:
        ldr w0, [x19, X11Window.fd]
        add x1, sp, frame.rx
        mov w2, 32
        bl x11_read_exact
        cbnz x0, .done
        add x5, sp, frame.rx
        ldrb w6, [x5, 0]
        cmp w6, 1
        b.eq .got_reply
        cbz w6, .fail_io
        mov x0, x19
        mov x1, x5
        bl _x11_dispatch_ev
        b .rd_lp

    .got_reply:
        add x5, sp, frame.rx
        ldrb w22, [x5, 1]           // syms_per_keycode
        ldr w23, [x5, 4]            // extra_dwords
        mov w4, w23
        cmp w4, w21
        b.ls .cp_cnt
        mov w4, w21
    .cp_cnt:
        sub w23, w23, w4
        lsl w2, w4, 2
        cbz w2, .drain_lp
        ldr w0, [x19, X11Window.fd]
        mov x1, x20
        bl x11_read_exact
        cbnz x0, .done
    .drain_lp:
        cbz w23, .ret_syms
        mov w4, w23
        cmp w4, 64
        b.ls .dr_cnt
        mov w4, 64
    .dr_cnt:
        sub w23, w23, w4
        lsl w2, w4, 2
        ldr w0, [x19, X11Window.fd]
        add x1, sp, frame.drain
        bl x11_read_exact
        cbnz x0, .done
        b .drain_lp
    .ret_syms:
        mov w0, w22
        b .done
    .fail_io:
        mov x0, -sys.EIO
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

_a64_s_env_xauth: byte "XAUTHORITY=", 0
_a64_s_env_home:  byte "HOME=", 0
_a64_s_dot_xauth: byte "/.Xauthority", 0
_a64_s_mit:       byte "MIT-MAGIC-COOKIE-1", 0
_a64_s_env_disp:  byte "DISPLAY=", 0
_a64_s_x11_pfx:   byte "/tmp/.X11-unix/X"
_a64_s_wm_class:  byte "kyogre", 0
_a64_s_wm_proto:  byte "WM_PROTOCOLS", 0
_a64_s_wm_del:    byte "WM_DELETE_WINDOW", 0
_a64_s_net_wtype: byte "_NET_WM_WINDOW_TYPE", 0
_a64_s_net_wnorm: byte "_NET_WM_WINDOW_TYPE_NORMAL", 0
_a64_s_net_mr:    byte "_NET_WM_MOVERESIZE", 0
_a64_s_net_state: byte "_NET_WM_STATE", 0
_a64_s_net_max_v: byte "_NET_WM_STATE_MAXIMIZED_VERT", 0
_a64_s_net_max_h: byte "_NET_WM_STATE_MAXIMIZED_HORZ", 0
_a64_s_net_fs:    byte "_NET_WM_STATE_FULLSCREEN", 0
_a64_s_wm_chg:    byte "WM_CHANGE_STATE", 0
_a64_s_motif:     byte "_MOTIF_WM_HINTS", 0
_a64_s_kde_blur:  byte "_KDE_NET_WM_BLUR_BEHIND_REGION", 0

end
end
