// std/os/linux_window.asm — Layer 2: Unified Zero-Dependency Linux Windowing (Wayland + X11, x86-64)
// Dependencies: Layer 0 (abi/linux, abi/wayland, abi/x11), Layer 1 (mem), Layer 2 (os/linux, os/wayland, os/x11).
// ZERO libwayland-client, ZERO libX11, ZERO libxcb, ZERO libc, ZERO hidden globals!
// Auto-selects native Wayland when WAYLAND_DISPLAY is present and falls back seamlessly to X11
// when DISPLAY is present (or select explicitly via win_open_backend).
// Caller-owned LinuxWindow & wl.LinuxInput (288B, layout-compatible with WinInput).
// All routines are contract-verified by kyogre advise --contracts.

if_arch x86_64
bits 64

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../abi/x11.asm" as x11p
import "wayland.asm" as wayland
import "x11.asm" as x11

LINUX_WIN_AUTO    = 0           // try Wayland first, fall back to X11
LINUX_WIN_WAYLAND = 1           // force native Wayland
LINUX_WIN_X11     = 2           // force native X11

// Caller-owned unified Linux window handle (16496 bytes; embeds Wayland/X11 union storage)
// Note: X11Window.SIZE (16480) > WlWindow.SIZE (8304), so 16480B holds either backend cleanly!
struct LinuxWindow
    backend:   u32              // +0   LINUX_WIN_WAYLAND (1) or LINUX_WIN_X11 (2), 0 if closed
    width:     u32              // +4
    height:    u32              // +8
    _pad0:     u32              // +12
    storage:   u8[x11.X11Window.SIZE] // +16..16495 (holds WlWindow or X11Window)
end
assert LinuxWindow.SIZE == 16496
assert x11.X11Window.SIZE >= wayland.WlWindow.SIZE

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract win_key_down
    inputs    rdi, rsi
    outputs   rax
    clobbers  rsi, flags
    stack_max 0
    stack_net 0
end

contract win_key_pressed
    inputs    rdi, rsi
    outputs   rax
    clobbers  rsi, flags
    stack_max 0
    stack_net 0
end

contract win_open_backend
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 17216
    stack_net 0
end

contract win_open
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 17248
    stack_net 0
end

contract win_poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract win_present_xrgb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 336
    stack_net 0
end

contract win_present_rgba32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 336
    stack_net 0
end

contract win_resize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 384
    stack_net 0
end

contract win_start_move
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract win_backbuf_ptr
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdi, flags
    stack_max 0
    stack_net 0
end

contract win_commit_backbuf
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract win_has_dmabuf
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract win_create_dmabuf_buffer
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 304
    stack_net 0
end

contract win_destroy_buffer
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract win_present_buffer
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract win_track_buffer
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rdi, flags
    stack_max 0
    stack_net 0
end

contract win_buffer_busy
    inputs    rdi, rsi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract win_pump_events
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract win_set_app_id
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract win_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract win_handle_chrome
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 304
    stack_net 0
end

contract win_check_resize
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 432
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// win_key_down(rdi=wl.LinuxInput*, esi=evdev_keycode) -> eax=1 if currently held down, else 0
win_key_down:
    test rdi, rdi
    jz .z
    and esi, 0xff
    movzx eax, byte [rdi + wl.LinuxInput.key_down + rsi]
    and eax, 1
    ret
.z:
    xor eax, eax
    ret

// win_key_pressed(rdi=wl.LinuxInput*, esi=evdev_keycode) -> eax=1 if pressed since last poll (consumes pulse)
win_key_pressed:
    test rdi, rdi
    jz .z
    and esi, 0xff
    movzx eax, byte [rdi + wl.LinuxInput.key_down + rsi]
    and byte [rdi + wl.LinuxInput.key_down + rsi], 1
    shr eax, 1
    and eax, 1
    ret
.z:
    xor eax, eax
    ret

// win_open_backend(rdi=LinuxWindow*, rsi=wl.LinuxInput*, rdx=envp, ecx=width|(backend<<24), r8d=height, r9=title_cstr) -> rax=0/-err
// Note: backend is packed in ecx[31:24] (0=AUTO, 1=WAYLAND, 2=X11), width in ecx[23:0].
win_open_backend:
    frame save rbx, r12, r13, r14, r15, locals(title: u64, mode: u32), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi                // LinuxWindow*
        mov r12, rsi                // LinuxInput*
        mov r13, rdx                // envp
        mov eax, ecx
        shr eax, 24
        mov [rsp + frame.mode], eax
        and ecx, 0x00ffffff
        mov r14d, ecx               // width
        mov r15d, r8d               // height
        mov [rsp + frame.title], r9

        mov dword [rbx + LinuxWindow.backend], 0
        mov [rbx + LinuxWindow.width], r14d
        mov [rbx + LinuxWindow.height], r15d

        cmp dword [rsp + frame.mode], LINUX_WIN_X11
        je .try_x11

        // Try native Wayland first (AUTO or WAYLAND)
        lea rdi, [rbx + LinuxWindow.storage]
        mov rsi, r12
        mov rdx, r13
        mov ecx, r14d
        mov r8d, r15d
        mov r9, [rsp + frame.title]
        call wayland.wl_open
        test rax, rax
        jnz .wl_failed
        mov dword [rbx + LinuxWindow.backend], LINUX_WIN_WAYLAND
        // Propagate compositor's initial configured dimensions back into LinuxWindow.width/height!
        mov eax, [rbx + LinuxWindow.storage + wayland.WlWindow.width]
        mov [rbx + LinuxWindow.width], eax
        mov eax, [rbx + LinuxWindow.storage + wayland.WlWindow.height]
        mov [rbx + LinuxWindow.height], eax
        xor eax, eax
        jmp .done

    .wl_failed:
        cmp dword [rsp + frame.mode], LINUX_WIN_WAYLAND
        je .done

    .try_x11:
        lea rdi, [rbx + LinuxWindow.storage]
        mov rsi, r12
        mov rdx, r13
        mov ecx, r14d
        mov r8d, r15d
        mov r9, [rsp + frame.title]
        call x11.x11_open
        test rax, rax
        jnz .done
        mov dword [rbx + LinuxWindow.backend], LINUX_WIN_X11
        xor eax, eax
        jmp .done

    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// win_open(rdi=LinuxWindow*, rsi=wl.LinuxInput*, rdx=envp, ecx=width, r8d=height, r9=title_cstr) -> rax=0/-err
// Auto-detects Wayland (preferred) or X11 fallback.
win_open:
    and ecx, 0x00ffffff
    jmp win_open_backend

// win_poll(rdi=LinuxWindow*, esi=timeout_ms) -> rax=0 ok / -err
win_poll:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.wl_poll
    cmp eax, LINUX_WIN_X11
    je x11.x11_poll
.bad:
    mov rax, -sys.EINVAL
    ret

// win_present_xrgb32(rdi=LinuxWindow*, rsi=u32* xrgb_pixels) -> rax=0 ok / -err
win_present_xrgb32:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.wl_present_xrgb32
    cmp eax, LINUX_WIN_X11
    je x11.x11_present_xrgb32
.bad:
    mov rax, -sys.EINVAL
    ret

// win_present_rgba32(rdi=LinuxWindow*, rsi=u32* rgba_pixels) -> rax=0 ok / -err
win_present_rgba32:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.wl_present_rgba32
    cmp eax, LINUX_WIN_X11
    je x11.x11_present_rgba32
.bad:
    mov rax, -sys.EINVAL
    ret

// win_resize(rdi=LinuxWindow*, esi=new_w, edx=new_h) -> rax=0 ok / -err
win_resize:
    frame save rbx, r12, r13, align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12d, esi
        mov r13d, edx
        mov eax, [rbx + LinuxWindow.backend]
        lea rdi, [rbx + LinuxWindow.storage]
        cmp eax, LINUX_WIN_WAYLAND
        je .do_wl
        cmp eax, LINUX_WIN_X11
        je .do_x11
    .bad:
        mov rax, -sys.EINVAL
        jmp .done
    .do_wl:
        call wayland.wl_resize
        jmp .chk
    .do_x11:
        call x11.x11_resize
    .chk:
        test rax, rax
        jnz .done
        mov [rbx + LinuxWindow.width], r12d
        mov [rbx + LinuxWindow.height], r13d
    .done:
    end
    ret

// win_start_move(rdi=LinuxWindow*) -> rax=0 ok / -err
win_start_move:
    test rdi, rdi
    jz .bad
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .ok
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_start_move
.ok:
    xor eax, eax
    ret
.bad:
    mov rax, -sys.EINVAL
    ret

// win_backbuf_ptr(rdi=LinuxWindow*) -> rax=u32* active SHM backbuffer (Wayland) or 0 (X11)
win_backbuf_ptr:
    test rdi, rdi
    jz .z
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .z
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_backbuf_ptr
.z:
    xor eax, eax
    ret

// win_commit_backbuf(rdi=LinuxWindow*) -> rax=0 ok / -err (Wayland direct backbuffer commit)
win_commit_backbuf:
    test rdi, rdi
    jz .bad
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .bad
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_commit_backbuf
.bad:
    mov rax, -sys.EINVAL
    ret

// win_has_dmabuf(rdi=LinuxWindow*) -> eax=1 if zero-copy Wayland DMA-BUF supported, else 0
win_has_dmabuf:
    test rdi, rdi
    jz .no
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .no
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_has_dmabuf
.no:
    xor eax, eax
    ret

// win_create_dmabuf_buffer(rdi=LinuxWindow*, esi=dmabuf_fd, edx=w, ecx=h, r8d=stride, r9d=fourcc) -> eax=wl_buf_id / 0
win_create_dmabuf_buffer:
    test rdi, rdi
    jz .no
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .no
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_create_dmabuf_buffer
.no:
    xor eax, eax
    ret

// win_destroy_buffer(rdi=LinuxWindow*, esi=wl_buf_id) -> rax=0 / -err
win_destroy_buffer:
    test rdi, rdi
    jz .ok
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .ok
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_destroy_buffer
.ok:
    xor eax, eax
    ret

// win_present_buffer(rdi=LinuxWindow*, esi=wl_buf_id) -> rax=0 / -err
win_present_buffer:
    test rdi, rdi
    jz .bad
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .bad
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_present_buffer
.bad:
    mov rax, -sys.EINVAL
    ret

// win_track_buffer(rdi=LinuxWindow*, esi=slot(0..3), edx=wl_buf_id)
win_track_buffer:
    test rdi, rdi
    jz .done
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .done
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_track_buffer
.done:
    ret

// win_buffer_busy(rdi=LinuxWindow*, esi=slot(0..3)) -> eax=1 if compositor owns buffer, else 0
win_buffer_busy:
    test rdi, rdi
    jz .free
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .free
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_buffer_busy
.free:
    xor eax, eax
    ret

// win_pump_events(rdi=LinuxWindow*, esi=timeout_ms) -> rax=0 / -err
// Drains Wayland wire events (including wl_buffer.release) without clearing latched key_pressed pulses.
win_pump_events:
    test rdi, rdi
    jz .ok
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .ok
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.wl_poll
.ok:
    xor eax, eax
    ret

// win_set_app_id(rdi=LinuxWindow*, rsi=app_id_cstr)
// Sets custom Wayland xdg_toplevel app_id & X11 WM_CLASS (call before win_open for initialClass!).
win_set_app_id:
    test rdi, rdi
    jz .done
    mov [rdi + LinuxWindow.storage + wayland.WlWindow.app_id_ptr], rsi
    mov [rdi + LinuxWindow.storage + x11.X11Window.app_id_ptr], rsi
.done:
    ret

// win_close(rdi=LinuxWindow*) -> rax=0
win_close:
    test rdi, rdi
    jz .ok
    mov eax, [rdi + LinuxWindow.backend]
    mov dword [rdi + LinuxWindow.backend], 0
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.wl_close
    cmp eax, LINUX_WIN_X11
    je x11.x11_close
.ok:
    xor eax, eax
    ret

// win_handle_chrome(rdi=LinuxWindow*, rsi=wl.LinuxInput*, edx=chrome_h) -> rax
// Consistent stdlib window chrome & close-button handler across Wayland & X11:
//   returns 1 -> close requested (compositor close, Esc, OR top-right [X] button clicked!)
//   returns 2 -> titlebar drag started (win_start_move triggered; click pulse consumed)
//   returns 0 -> event belongs to app viewport
win_handle_chrome:
    frame save rbx, r12, align 16
        test rdi, rdi
        jz .ret0
        test rsi, rsi
        jz .ret0
        mov rbx, rdi                // LinuxWindow*
        mov r12, rsi                // LinuxInput*

        // 1. Compositor close (xdg_toplevel.close / WM_DELETE_WINDOW) or Esc already latched
        cmp dword [r12 + wl.LinuxInput.quit_req], 0
        jne .ret1

        // 2. Check left-button click pulse (bit 8 = 0x100) in chrome region [0 .. chrome_h)
        test edx, edx
        jz .ret0
        mov eax, [r12 + wl.LinuxInput.mouse_buttons]
        test eax, 0x100
        jz .ret0
        mov ecx, [r12 + wl.LinuxInput.mouse_y]
        test ecx, ecx
        js .ret0
        cmp ecx, edx
        jae .ret0

        // Inside titlebar chrome: consume the left-click pulse so viewport doesn't start dragging
        and dword [r12 + wl.LinuxInput.mouse_buttons], 0xfffffeff

        // Top-right close button [X] hit-test: y < 32 and x >= win.width - 36
        cmp ecx, 32
        jae .start_mv
        mov eax, [r12 + wl.LinuxInput.mouse_x]
        mov r8d, [rbx + LinuxWindow.width]
        sub r8d, 36
        cmp eax, r8d
        jl .start_mv
        mov dword [r12 + wl.LinuxInput.quit_req], 1
        jmp .ret1

    .start_mv:
        mov rdi, rbx
        call win_start_move
        mov eax, 2
        jmp .done
    .ret1:
        mov eax, 1
        jmp .done
    .ret0:
        xor eax, eax
    .done:
    end
    ret

// win_check_resize(rdi=LinuxWindow*, rsi=wl.LinuxInput*, edx=max_w, ecx=max_h) -> rax
// Consistent stdlib dynamic resize helper:
//   returns 1   -> window resized (win_resize called, win.width/height updated!)
//   returns 0   -> no resize pending (or clamped dimensions unchanged)
//   returns < 0 -> win_resize error
win_check_resize:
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
        cmp eax, [rdi + LinuxWindow.width]
        jne .do_res
        cmp r8d, [rdi + LinuxWindow.height]
        je .ret0
    .do_res:
        mov esi, eax
        mov edx, r8d
        call win_resize
        test rax, rax
        jnz .done
        mov eax, 1
        jmp .done
    .ret0:
        xor eax, eax
    .done:
    end
    ret

end
end
