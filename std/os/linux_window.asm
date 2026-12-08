// std/os/linux_window.asm — Layer 2: Unified Zero-Dependency Linux Windowing (Wayland + X11, x86-64 & AArch64)
// Dependencies: Layer 0 (abi/linux, abi/wayland, abi/x11), Layer 1 (mem), Layer 2 (os/linux, os/wayland, os/x11).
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
if_arch x86_64
import "x11.asm" as x11
X11_WIN_SIZE = x11.X11Window.SIZE
elseif_arch aarch64
import "x11.asm" as x11c
X11_WIN_SIZE = x11c.X11Window.SIZE
end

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
// x86-64 Implementation (SysV AMD64)
// ============================================================================
if_arch x86_64
bits 64

contract key_down
    inputs    rdi, rsi
    outputs   rax
    clobbers  rsi, flags
    stack_max 0
    stack_net 0
end

contract key_pressed
    inputs    rdi, rsi
    outputs   rax
    clobbers  rsi, flags
    stack_max 0
    stack_net 0
end

contract set_app_id
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract set_config
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract open_backend
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 17216
    stack_net 0
end

contract open
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 17248
    stack_net 0
end

contract open_fd
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 13248
    stack_net 0
end

contract fd
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract pump
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract pump_events
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 544
    stack_net 0
end

contract next_event
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, flags
    stack_max 0
    stack_net 0
end

contract state
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract has_blur
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract op
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 432
    stack_net 0
end

contract take_keymap_fd
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdi, flags
    stack_max 0
    stack_net 0
end

contract present_xrgb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 336
    stack_net 0
end

contract present_argb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 336
    stack_net 0
end

contract present_rgba32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 336
    stack_net 0
end

contract resize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 384
    stack_net 0
end

contract start_move
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract backbuf_ptr
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdi, flags
    stack_max 0
    stack_net 0
end

contract commit_backbuf
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract has_dmabuf
    inputs    rdi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract create_dmabuf_buffer
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 304
    stack_net 0
end

contract destroy_buffer
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract present_buffer
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract track_buffer
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rdi, flags
    stack_max 0
    stack_net 0
end

contract buffer_busy
    inputs    rdi, rsi
    outputs   rax
    clobbers  rdi, flags
    stack_max 0
    stack_net 0
end

contract close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 272
    stack_net 0
end

contract handle_chrome
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 304
    stack_net 0
end

contract check_resize
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 432
    stack_net 0
end

region text, align=16

// key_down(rdi=wl.LinuxInput*, esi=evdev_keycode) -> eax=1 if currently held down, else 0
key_down:
    test rdi, rdi
    jz .z
    and esi, 0xff
    movzx eax, byte [rdi + wl.LinuxInput.key_down + rsi]
    and eax, 1
    ret
.z:
    xor eax, eax
    ret

// key_pressed(rdi=wl.LinuxInput*, esi=evdev_keycode) -> eax=1 if pressed since last poll (consumes pulse)
key_pressed:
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

// set_app_id(rdi=LinuxWindow*, rsi=app_id_cstr)
// Sets custom Wayland xdg_toplevel app_id & X11 WM_CLASS (call before open for initialClass!).
set_app_id:
    test rdi, rdi
    jz .done
    mov [rdi + LinuxWindow.storage + wayland.WlWindow.app_id_ptr], rsi
    mov [rdi + LinuxWindow.storage + x11.X11Window.app_id_ptr], rsi
.done:
    ret

// set_config(rdi=LinuxWindow*, esi=cfg_flags)
// Sets wl.WIN_CFG_* flags in LinuxWindow.cfg_flags and both backend headers.
set_config:
    test rdi, rdi
    jz .done
    mov [rdi + LinuxWindow.cfg_flags], esi
    mov [rdi + LinuxWindow.storage + wayland.WlWindow.cfg_flags], esi
    mov [rdi + LinuxWindow.storage + x11.X11Window.cfg_flags], esi
.done:
    ret

// open_backend(rdi=LinuxWindow*, rsi=wl.LinuxInput*, rdx=envp, ecx=width|(backend<<24), r8d=height, r9=title_cstr) -> rax=0/-err
// Note: backend is packed in ecx[31:24] (0=AUTO, 1=WAYLAND, 2=X11), width in ecx[23:0].
// Preserves app_id AND cfg_flags across LINUX_WIN_AUTO Wayland->X11 fallback!
open_backend:
    frame save rbx, r12, r13, r14, r15, locals(title: u64, app_id: u64, mode: u32, _p0: u32), align 16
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

        // Snapshot app_id before Wayland attempt so AUTO fallback restores it into X11Window
        mov rax, [rbx + LinuxWindow.storage + wayland.WlWindow.app_id_ptr]
        mov [rsp + frame.app_id], rax

        mov dword [rbx + LinuxWindow.backend], 0
        mov [rbx + LinuxWindow.width], r14d
        mov [rbx + LinuxWindow.height], r15d

        cmp dword [rsp + frame.mode], LINUX_WIN_X11
        je .try_x11

        // Propagate cfg_flags & app_id into WlWindow right before wl_open
        lea rdi, [rbx + LinuxWindow.storage]
        mov esi, [rbx + LinuxWindow.cfg_flags]
        call wayland.set_config
        lea rdi, [rbx + LinuxWindow.storage]
        mov rsi, [rsp + frame.app_id]
        call wayland.set_app_id

        // Try native Wayland first (AUTO or WAYLAND)
        lea rdi, [rbx + LinuxWindow.storage]
        mov rsi, r12
        mov rdx, r13
        mov ecx, r14d
        mov r8d, r15d
        mov r9, [rsp + frame.title]
        call wayland.open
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
        // Restore app_id and cfg_flags into X11Window before x11_open
        lea rdi, [rbx + LinuxWindow.storage]
        mov rsi, [rsp + frame.app_id]
        call x11.set_app_id
        lea rdi, [rbx + LinuxWindow.storage]
        mov esi, [rbx + LinuxWindow.cfg_flags]
        call x11.set_config

        lea rdi, [rbx + LinuxWindow.storage]
        mov rsi, r12
        mov rdx, r13
        mov ecx, r14d
        mov r8d, r15d
        mov r9, [rsp + frame.title]
        call x11.open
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

// open(rdi=LinuxWindow*, rsi=wl.LinuxInput*, rdx=envp, ecx=width, r8d=height, r9=title_cstr) -> rax=0/-err
// Auto-detects Wayland (preferred) or X11 fallback.
open:
    and ecx, 0x00ffffff
    jmp open_backend

// open_fd(rdi=LinuxWindow*, esi=backend, edx=fd, ecx=w, r8d=h, r9=title_cstr, [rsp+8]=input_ptr) -> rax=0/-err
// Opens a pre-connected AF_UNIX Wayland (LINUX_WIN_WAYLAND) or X11 (LINUX_WIN_X11) socket fd.
open_fd:
    mov r10, [rsp + 8]              // 7th SysV AMD64 arg: input_ptr
    frame save rbx, r12, r13, r14, r15, locals(title: u64, inp: u64, fd: i32, backend: u32), align 16
        test rdi, rdi
        jz .bad
        test edx, edx
        js .bad
        test ecx, ecx
        jz .bad
        test r8d, r8d
        jz .bad
        mov rbx, rdi                // LinuxWindow*
        mov [rsp + frame.backend], esi
        mov [rsp + frame.fd], edx
        mov r14d, ecx               // w
        mov r15d, r8d               // h
        mov [rsp + frame.title], r9
        mov [rsp + frame.inp], r10

        mov dword [rbx + LinuxWindow.backend], 0
        mov [rbx + LinuxWindow.width], r14d
        mov [rbx + LinuxWindow.height], r15d

        cmp esi, LINUX_WIN_WAYLAND
        je .do_wl
        cmp esi, LINUX_WIN_X11
        je .do_x11
        jmp .bad

    .do_wl:
        lea rdi, [rbx + LinuxWindow.storage]
        mov esi, [rbx + LinuxWindow.cfg_flags]
        call wayland.set_config

        lea rdi, [rbx + LinuxWindow.storage]
        mov esi, [rsp + frame.fd]
        mov edx, r14d
        mov ecx, r15d
        mov r8, [rsp + frame.title]
        mov r9, [rsp + frame.inp]
        call wayland.open_fd
        test rax, rax
        jnz .done
        mov dword [rbx + LinuxWindow.backend], LINUX_WIN_WAYLAND
        mov eax, [rbx + LinuxWindow.storage + wayland.WlWindow.width]
        mov [rbx + LinuxWindow.width], eax
        mov eax, [rbx + LinuxWindow.storage + wayland.WlWindow.height]
        mov [rbx + LinuxWindow.height], eax
        xor eax, eax
        jmp .done

    .do_x11:
        lea rdi, [rbx + LinuxWindow.storage]
        mov esi, [rbx + LinuxWindow.cfg_flags]
        call x11.set_config

        lea rdi, [rbx + LinuxWindow.storage]
        mov esi, [rsp + frame.fd]
        mov edx, r14d
        mov ecx, r15d
        mov r8, [rsp + frame.title]
        mov r9, [rsp + frame.inp]
        call x11.open_fd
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

// fd(rdi=LinuxWindow*) -> eax=socket fd or -1
fd:
    test rdi, rdi
    jz .none
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.fd
    cmp eax, LINUX_WIN_X11
    je x11.fd
.none:
    mov rax, -1
    ret

// poll(rdi=LinuxWindow*, esi=timeout_ms) -> rax=0 ok / -err
poll:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.poll
    cmp eax, LINUX_WIN_X11
    je x11.poll
.bad:
    mov rax, -sys.EINVAL
    ret

// pump(rdi=LinuxWindow*, esi=timeout_ms) -> rax=0 ok / -err
// Unified event pump for both Wayland and X11 backends.
pump:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.pump
    cmp eax, LINUX_WIN_X11
    je x11.pump
.bad:
    mov rax, -sys.EINVAL
    ret

// pump_events(rdi=LinuxWindow*, esi=timeout_ms) -> rax=0 / -err
// Legacy helper: drains Wayland wire events (including wl_buffer.release) without clearing latched key_pressed pulses.
pump_events:
    test rdi, rdi
    jz .ok
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .ok
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.poll
.ok:
    xor eax, eax
    ret

// next_event(rdi=LinuxWindow*, rsi=wl.InputEvent*) -> rax=1 popped / 0 empty
next_event:
    test rdi, rdi
    jz .empty
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.next_event
    cmp eax, LINUX_WIN_X11
    je x11.next_event
.empty:
    xor eax, eax
    ret

// state(rdi=LinuxWindow*) -> eax=wl.WIN_STATE_* bitmask
state:
    test rdi, rdi
    jz .z
    mov eax, [rdi + LinuxWindow.backend]
    cmp eax, LINUX_WIN_WAYLAND
    jne .chk_x11
    mov eax, [rdi + LinuxWindow.storage + wayland.WlWindow.win_state]
    ret
.chk_x11:
    cmp eax, LINUX_WIN_X11
    jne .z
    mov eax, [rdi + LinuxWindow.storage + x11.X11Window.win_state]
    ret
.z:
    xor eax, eax
    ret

// has_blur(rdi=LinuxWindow*) -> rax=1 if blur supported, else 0
has_blur:
    xor eax, eax
    test rdi, rdi
    jz .z
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .chk_x11
    cmp dword [rdi + LinuxWindow.storage + wayland.WlWindow.blur_mgr_id], 0
    setne al
    ret
.chk_x11:
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_X11
    jne .z
    cmp dword [rdi + LinuxWindow.storage + x11.X11Window.atom_kde_blur], 0
    setne al
.z:
    ret

// op(rdi=LinuxWindow*, esi=op, rdx=arg0, rcx=arg1) -> rax=0 ok / -err
op:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.op
    cmp eax, LINUX_WIN_X11
    je x11.op
.bad:
    mov rax, -sys.EINVAL
    ret

// take_keymap_fd(rdi=LinuxWindow*, rsi=u32* out_size) -> eax=fd or -1
// Delegates to wl_take_keymap_fd on Wayland; returns -1 on X11.
take_keymap_fd:
    test rdi, rdi
    jz .none
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .none
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.take_keymap_fd
.none:
    mov rax, -1
    ret

// present_xrgb32(rdi=LinuxWindow*, rsi=u32* xrgb_pixels) -> rax=0 ok / -err
present_xrgb32:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.present_xrgb32
    cmp eax, LINUX_WIN_X11
    je x11.present_xrgb32
.bad:
    mov rax, -sys.EINVAL
    ret

// present_argb32(rdi=LinuxWindow*, rsi=u32* argb_pixels) -> rax=0 ok / -err
present_argb32:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.present_argb32
    cmp eax, LINUX_WIN_X11
    je x11.present_argb32
.bad:
    mov rax, -sys.EINVAL
    ret

// present_rgba32(rdi=LinuxWindow*, rsi=u32* rgba_pixels) -> rax=0 ok / -err
present_rgba32:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + LinuxWindow.backend]
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.present_rgba32
    cmp eax, LINUX_WIN_X11
    je x11.present_rgba32
.bad:
    mov rax, -sys.EINVAL
    ret

// resize(rdi=LinuxWindow*, esi=new_w, edx=new_h) -> rax=0 ok / -err
resize:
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
        call wayland.resize
        jmp .chk
    .do_x11:
        call x11.resize
    .chk:
        test rax, rax
        jnz .done
        mov [rbx + LinuxWindow.width], r12d
        mov [rbx + LinuxWindow.height], r13d
    .done:
    end
    ret

// start_move(rdi=LinuxWindow*) -> rax=0 ok / -err
start_move:
    test rdi, rdi
    jz .bad
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .ok
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.start_move
.ok:
    xor eax, eax
    ret
.bad:
    mov rax, -sys.EINVAL
    ret

// backbuf_ptr(rdi=LinuxWindow*) -> rax=u32* active SHM backbuffer (Wayland) or 0 (X11)
backbuf_ptr:
    test rdi, rdi
    jz .z
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .z
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.backbuf_ptr
.z:
    xor eax, eax
    ret

// commit_backbuf(rdi=LinuxWindow*) -> rax=0 ok / -err (Wayland direct backbuffer commit)
commit_backbuf:
    test rdi, rdi
    jz .bad
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .bad
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.commit_backbuf
.bad:
    mov rax, -sys.EINVAL
    ret

// has_dmabuf(rdi=LinuxWindow*) -> eax=1 if zero-copy Wayland DMA-BUF supported, else 0
has_dmabuf:
    test rdi, rdi
    jz .no
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .no
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.has_dmabuf
.no:
    xor eax, eax
    ret

// create_dmabuf_buffer(rdi=LinuxWindow*, esi=dmabuf_fd, edx=w, ecx=h, r8d=stride, r9d=fourcc) -> eax=wl_buf_id / 0
create_dmabuf_buffer:
    test rdi, rdi
    jz .no
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .no
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.create_dmabuf_buffer
.no:
    xor eax, eax
    ret

// destroy_buffer(rdi=LinuxWindow*, esi=wl_buf_id) -> rax=0 / -err
destroy_buffer:
    test rdi, rdi
    jz .ok
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .ok
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.destroy_buffer
.ok:
    xor eax, eax
    ret

// present_buffer(rdi=LinuxWindow*, esi=wl_buf_id) -> rax=0 / -err
present_buffer:
    test rdi, rdi
    jz .bad
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .bad
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.present_buffer
.bad:
    mov rax, -sys.EINVAL
    ret

// track_buffer(rdi=LinuxWindow*, esi=slot(0..3), edx=wl_buf_id)
track_buffer:
    test rdi, rdi
    jz .done
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .done
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.track_buffer
.done:
    ret

// buffer_busy(rdi=LinuxWindow*, esi=slot(0..3)) -> eax=1 if compositor owns buffer, else 0
buffer_busy:
    test rdi, rdi
    jz .free
    cmp dword [rdi + LinuxWindow.backend], LINUX_WIN_WAYLAND
    jne .free
    lea rdi, [rdi + LinuxWindow.storage]
    jmp wayland.buffer_busy
.free:
    xor eax, eax
    ret

// close(rdi=LinuxWindow*) -> rax=0
close:
    test rdi, rdi
    jz .ok
    mov eax, [rdi + LinuxWindow.backend]
    mov dword [rdi + LinuxWindow.backend], 0
    lea rdi, [rdi + LinuxWindow.storage]
    cmp eax, LINUX_WIN_WAYLAND
    je wayland.close
    cmp eax, LINUX_WIN_X11
    je x11.close
.ok:
    xor eax, eax
    ret

// handle_chrome(rdi=LinuxWindow*, rsi=wl.LinuxInput*, edx=chrome_h) -> rax
// Consistent stdlib window chrome & close-button handler across Wayland & X11:
//   returns 1 -> close requested (compositor close, Esc, OR top-right [X] button clicked!)
//   returns 2 -> titlebar drag started (start_move triggered; click pulse consumed)
//   returns 0 -> event belongs to app viewport
handle_chrome:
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
        call start_move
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

// check_resize(rdi=LinuxWindow*, rsi=wl.LinuxInput*, edx=max_w, ecx=max_h) -> rax
// Consistent stdlib dynamic resize helper:
//   returns 1   -> window resized (resize called, win.width/height updated!)
//   returns 0   -> no resize pending (or clamped dimensions unchanged)
//   returns < 0 -> resize error
check_resize:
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
        call resize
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

// ============================================================================
// AArch64 Implementation (AAPCS64)
// ============================================================================
elseif_arch aarch64

contract key_down
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract key_pressed
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end

contract set_app_id
    inputs    x0, x1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract set_config
    inputs    x0, x1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract open_backend
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 2944
    stack_net 0
end

contract open
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 2944
    stack_net 0
end

contract open_fd
    inputs    x0, x1, x2, x3, x4, x5, x6
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 1408
    stack_net 0
end

contract fd
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract poll
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 768
    stack_net 0
end

contract pump
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 768
    stack_net 0
end

contract pump_events
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 768
    stack_net 0
end

contract next_event
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x8, flags
    stack_max 0
    stack_net 0
end

contract state
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract has_blur
    inputs    x0
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract op
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 512
    stack_net 0
end

contract take_keymap_fd
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, flags
    stack_max 0
    stack_net 0
end

contract present_xrgb32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract present_argb32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract present_rgba32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract resize
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 576
    stack_net 0
end

contract start_move
    inputs    x0
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 320
    stack_net 0
end

contract backbuf_ptr
    inputs    x0
    outputs   x0
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end

contract commit_backbuf
    inputs    x0
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 352
    stack_net 0
end

contract has_dmabuf
    inputs    x0
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract create_dmabuf_buffer
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract destroy_buffer
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 320
    stack_net 0
end

contract present_buffer
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 352
    stack_net 0
end

contract track_buffer
    inputs    x0, x1, x2
    outputs   none
    clobbers  x0, x3, x4, flags
    stack_max 0
    stack_net 0
end

contract buffer_busy
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract close
    inputs    x0
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 64
    stack_net 0
end

contract handle_chrome
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 384
    stack_net 0
end

contract check_resize
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 640
    stack_net 0
end

region text, align=4

// key_down(x0=wl.LinuxInput*, w1=evdev_keycode) -> w0=1 if currently held down, else 0
align 4
key_down:
    cbz x0, .z
    and w1, w1, 0xff
    add x2, x0, wl.LinuxInput.key_down
    ldrb w0, [x2, x1]
    and w0, w0, 1
    ret
.z:
    mov x0, 0
    ret

// key_pressed(x0=wl.LinuxInput*, w1=evdev_keycode) -> w0=1 if pressed since last poll (consumes pulse)
align 4
key_pressed:
    cbz x0, .z
    and w1, w1, 0xff
    add x2, x0, wl.LinuxInput.key_down
    ldrb w0, [x2, x1]
    and w3, w0, 1
    strb w3, [x2, x1]
    lsr w0, w0, 1
    and w0, w0, 1
    ret
.z:
    mov x0, 0
    ret

// set_app_id(x0=LinuxWindow*, x1=app_id_cstr)
align 4
set_app_id:
    cbz x0, .done
    str x1, [x0, LinuxWindow.storage + wayland.WlWindow.app_id_ptr]
    str x1, [x0, LinuxWindow.storage + x11c.X11Window.app_id_ptr]
.done:
    ret

// set_config(x0=LinuxWindow*, w1=cfg_flags)
align 4
set_config:
    cbz x0, .done
    str w1, [x0, LinuxWindow.cfg_flags]
    str w1, [x0, LinuxWindow.storage + wayland.WlWindow.cfg_flags]
    str w1, [x0, LinuxWindow.storage + x11c.X11Window.cfg_flags]
.done:
    ret

// open_backend(x0=LinuxWindow*, x1=wl.LinuxInput*, x2=envp, w3=width|(backend<<24), w4=height, x5=title_cstr) -> x0=0/-err
align 4
open_backend:
    frame save x19, x20, x21, x22, x23, x24, x25, x26, x30, align 16
        cbz x0, .bad
        mov x19, x0                 // LinuxWindow*
        mov x20, x1                 // LinuxInput*
        mov x21, x2                 // envp
        lsr w22, w3, 24             // mode
        and w23, w3, 0x00ffffff     // width
        mov w24, w4                 // height
        mov x25, x5                 // title_cstr
        ldr x26, [x19, LinuxWindow.storage + wayland.WlWindow.app_id_ptr]

        str wzr, [x19, LinuxWindow.backend]
        str w23, [x19, LinuxWindow.width]
        str w24, [x19, LinuxWindow.height]

        cmp w22, LINUX_WIN_X11
        b.eq .try_x11

        // Propagate cfg_flags & app_id into WlWindow right before wl_open
        add x0, x19, LinuxWindow.storage
        ldr w1, [x19, LinuxWindow.cfg_flags]
        bl wayland.set_config
        add x0, x19, LinuxWindow.storage
        mov x1, x26
        bl wayland.set_app_id

        add x0, x19, LinuxWindow.storage
        mov x1, x20
        mov x2, x21
        mov w3, w23
        mov w4, w24
        mov x5, x25
        bl wayland.open
        cbnz x0, .wl_failed
        mov w9, LINUX_WIN_WAYLAND
        str w9, [x19, LinuxWindow.backend]
        ldr w9, [x19, LinuxWindow.storage + wayland.WlWindow.width]
        str w9, [x19, LinuxWindow.width]
        ldr w9, [x19, LinuxWindow.storage + wayland.WlWindow.height]
        str w9, [x19, LinuxWindow.height]
        mov x0, 0
        b .done

    .wl_failed:
        cmp w22, LINUX_WIN_WAYLAND
        b.eq .done

    .try_x11:
        // Restore app_id & cfg_flags into X11Window before x11_open
        add x0, x19, LinuxWindow.storage
        mov x1, x26
        bl x11c.set_app_id
        add x0, x19, LinuxWindow.storage
        ldr w1, [x19, LinuxWindow.cfg_flags]
        bl x11c.set_config

        add x0, x19, LinuxWindow.storage
        mov x1, x20
        mov x2, x21
        mov w3, w23
        mov w4, w24
        mov x5, x25
        bl x11c.open
        cbnz x0, .done
        mov w9, LINUX_WIN_X11
        str w9, [x19, LinuxWindow.backend]
        mov x0, 0
        b .done

    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// open(x0=LinuxWindow*, x1=wl.LinuxInput*, x2=envp, w3=width, w4=height, x5=title_cstr) -> x0=0/-err
align 4
open:
    and w3, w3, 0x00ffffff
    b open_backend

// open_fd(x0=LinuxWindow*, w1=backend, w2=fd, w3=w, w4=h, x5=title_cstr, x6=input_ptr) -> x0=0/-err
align 4
open_fd:
    frame save x19, x20, x21, x22, x23, x24, x25, x30, align 16
        cbz x0, .bad
        tbnz w2, 31, .bad
        cbz w3, .bad
        cbz w4, .bad
        mov x19, x0                 // LinuxWindow*
        mov w20, w1                 // backend
        mov w21, w2                 // fd
        mov w22, w3                 // w
        mov w23, w4                 // h
        mov x24, x5                 // title
        mov x25, x6                 // input_ptr

        str wzr, [x19, LinuxWindow.backend]
        str w22, [x19, LinuxWindow.width]
        str w23, [x19, LinuxWindow.height]

        cmp w20, LINUX_WIN_WAYLAND
        b.eq .do_wl
        cmp w20, LINUX_WIN_X11
        b.eq .do_x11
        b .bad

    .do_wl:
        add x0, x19, LinuxWindow.storage
        ldr w1, [x19, LinuxWindow.cfg_flags]
        bl wayland.set_config

        add x0, x19, LinuxWindow.storage
        mov w1, w21
        mov w2, w22
        mov w3, w23
        mov x4, x24
        mov x5, x25
        bl wayland.open_fd
        cbnz x0, .done
        mov w9, LINUX_WIN_WAYLAND
        str w9, [x19, LinuxWindow.backend]
        ldr w9, [x19, LinuxWindow.storage + wayland.WlWindow.width]
        str w9, [x19, LinuxWindow.width]
        ldr w9, [x19, LinuxWindow.storage + wayland.WlWindow.height]
        str w9, [x19, LinuxWindow.height]
        mov x0, 0
        b .done

    .do_x11:
        add x0, x19, LinuxWindow.storage
        ldr w1, [x19, LinuxWindow.cfg_flags]
        bl x11c.set_config

        add x0, x19, LinuxWindow.storage
        mov w1, w21
        mov w2, w22
        mov w3, w23
        mov x4, x24
        mov x5, x25
        bl x11c.open_fd
        cbnz x0, .done
        mov w9, LINUX_WIN_X11
        str w9, [x19, LinuxWindow.backend]
        mov x0, 0
        b .done

    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// fd(x0=LinuxWindow*) -> w0=socket fd or -1
align 4
fd:
    cbz x0, .none
    ldr w1, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w1, LINUX_WIN_WAYLAND
    b.eq wayland.fd
    cmp w1, LINUX_WIN_X11
    b.eq x11c.fd
.none:
    mov x0, -1
    ret

// poll(x0=LinuxWindow*, w1=timeout_ms) -> x0=0 ok / -err
align 4
poll:
    cbz x0, .bad
    ldr w2, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w2, LINUX_WIN_WAYLAND
    b.eq wayland.poll
    cmp w2, LINUX_WIN_X11
    b.eq x11c.poll
.bad:
    mov x0, -sys.EINVAL
    ret

// pump(x0=LinuxWindow*, w1=timeout_ms) -> x0=0 ok / -err
align 4
pump:
    cbz x0, .bad
    ldr w2, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w2, LINUX_WIN_WAYLAND
    b.eq wayland.pump
    cmp w2, LINUX_WIN_X11
    b.eq x11c.pump
.bad:
    mov x0, -sys.EINVAL
    ret

// pump_events(x0=LinuxWindow*, w1=timeout_ms) -> x0=0 / -err
align 4
pump_events:
    cbz x0, .ok
    ldr w2, [x0, LinuxWindow.backend]
    cmp w2, LINUX_WIN_WAYLAND
    b.ne .ok
    add x0, x0, LinuxWindow.storage
    b wayland.poll
.ok:
    mov x0, 0
    ret

// next_event(x0=LinuxWindow*, x1=wl.InputEvent*) -> x0=1 popped / 0 empty
align 4
next_event:
    cbz x0, .empty
    ldr w2, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w2, LINUX_WIN_WAYLAND
    b.eq wayland.next_event
    cmp w2, LINUX_WIN_X11
    b.eq x11c.next_event
.empty:
    mov x0, 0
    ret

// state(x0=LinuxWindow*) -> w0=wl.WIN_STATE_*
align 4
state:
    cbz x0, .z
    ldr w1, [x0, LinuxWindow.backend]
    cmp w1, LINUX_WIN_WAYLAND
    b.ne .chk_x11
    ldr w0, [x0, LinuxWindow.storage + wayland.WlWindow.win_state]
    ret
.chk_x11:
    cmp w1, LINUX_WIN_X11
    b.ne .z
    ldr w0, [x0, LinuxWindow.storage + x11c.X11Window.win_state]
    ret
.z:
    mov x0, 0
    ret

// has_blur(x0=LinuxWindow*) -> x0=1 if blur supported, else 0
align 4
has_blur:
    cbz x0, .z
    ldr w2, [x0, LinuxWindow.backend]
    cmp w2, LINUX_WIN_WAYLAND
    b.ne .chk_x11
    ldr w1, [x0, LinuxWindow.storage + wayland.WlWindow.blur_mgr_id]
    cmp w1, 0
    cset w0, ne
    ret
.chk_x11:
    cmp w2, LINUX_WIN_X11
    b.ne .z
    ldr w1, [x0, LinuxWindow.storage + x11c.X11Window.atom_kde_blur]
    cmp w1, 0
    cset w0, ne
    ret
.z:
    mov x0, 0
    ret

// op(x0=LinuxWindow*, w1=op, x2=arg0, x3=arg1) -> x0=0 ok / -err
align 4
op:
    cbz x0, .bad
    ldr w4, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w4, LINUX_WIN_WAYLAND
    b.eq wayland.op
    cmp w4, LINUX_WIN_X11
    b.eq x11c.op
.bad:
    mov x0, -sys.EINVAL
    ret

// take_keymap_fd(x0=LinuxWindow*, x1=u32* out_size) -> w0=fd or -1
align 4
take_keymap_fd:
    cbz x0, .none
    ldr w2, [x0, LinuxWindow.backend]
    cmp w2, LINUX_WIN_WAYLAND
    b.ne .none
    add x0, x0, LinuxWindow.storage
    b wayland.take_keymap_fd
.none:
    mov x0, -1
    ret

// present_xrgb32(x0=LinuxWindow*, x1=u32* xrgb_pixels) -> x0=0 ok / -err
align 4
present_xrgb32:
    cbz x0, .bad
    ldr w2, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w2, LINUX_WIN_WAYLAND
    b.eq wayland.present_xrgb32
    cmp w2, LINUX_WIN_X11
    b.eq x11c.present_xrgb32
.bad:
    mov x0, -sys.EINVAL
    ret

// present_argb32(x0=LinuxWindow*, x1=u32* argb_pixels) -> x0=0 ok / -err
align 4
present_argb32:
    cbz x0, .bad
    ldr w2, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w2, LINUX_WIN_WAYLAND
    b.eq wayland.present_argb32
    cmp w2, LINUX_WIN_X11
    b.eq x11c.present_argb32
.bad:
    mov x0, -sys.EINVAL
    ret

// present_rgba32(x0=LinuxWindow*, x1=u32* rgba_pixels) -> x0=0 ok / -err
align 4
present_rgba32:
    cbz x0, .bad
    ldr w2, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w2, LINUX_WIN_WAYLAND
    b.eq wayland.present_rgba32
    cmp w2, LINUX_WIN_X11
    b.eq x11c.present_rgba32
.bad:
    mov x0, -sys.EINVAL
    ret

// resize(x0=LinuxWindow*, w1=new_w, w2=new_h) -> x0=0 ok / -err
align 4
resize:
    frame save x19, x20, x21, x30, align 16
        cbz x0, .bad
        mov x19, x0
        mov w20, w1
        mov w21, w2
        ldr w3, [x19, LinuxWindow.backend]
        add x0, x19, LinuxWindow.storage
        cmp w3, LINUX_WIN_WAYLAND
        b.eq .do_wl
        cmp w3, LINUX_WIN_X11
        b.eq .do_x11
    .bad:
        mov x0, -sys.EINVAL
        b .done
    .do_wl:
        bl wayland.resize
        b .chk
    .do_x11:
        bl x11c.resize
    .chk:
        cbnz x0, .done
        str w20, [x19, LinuxWindow.width]
        str w21, [x19, LinuxWindow.height]
    .done:
    end
    ret

// start_move(x0=LinuxWindow*) -> x0=0 ok / -err
align 4
start_move:
    cbz x0, .bad
    ldr w1, [x0, LinuxWindow.backend]
    cmp w1, LINUX_WIN_WAYLAND
    b.ne .ok
    add x0, x0, LinuxWindow.storage
    b wayland.start_move
.ok:
    mov x0, 0
    ret
.bad:
    mov x0, -sys.EINVAL
    ret

// backbuf_ptr(x0=LinuxWindow*) -> x0=u32* active SHM backbuffer (Wayland) or 0 (X11)
align 4
backbuf_ptr:
    cbz x0, .z
    ldr w1, [x0, LinuxWindow.backend]
    cmp w1, LINUX_WIN_WAYLAND
    b.ne .z
    add x0, x0, LinuxWindow.storage
    b wayland.backbuf_ptr
.z:
    mov x0, 0
    ret

// commit_backbuf(x0=LinuxWindow*) -> x0=0 ok / -err
align 4
commit_backbuf:
    cbz x0, .bad
    ldr w1, [x0, LinuxWindow.backend]
    cmp w1, LINUX_WIN_WAYLAND
    b.ne .bad
    add x0, x0, LinuxWindow.storage
    b wayland.commit_backbuf
.bad:
    mov x0, -sys.EINVAL
    ret

// has_dmabuf(x0=LinuxWindow*) -> x0=1 if zero-copy Wayland DMA-BUF supported, else 0
align 4
has_dmabuf:
    cbz x0, .no
    ldr w1, [x0, LinuxWindow.backend]
    cmp w1, LINUX_WIN_WAYLAND
    b.ne .no
    add x0, x0, LinuxWindow.storage
    b wayland.has_dmabuf
.no:
    mov x0, 0
    ret

// create_dmabuf_buffer(x0=LinuxWindow*, w1=dmabuf_fd, w2=w, w3=h, w4=stride, w5=fourcc) -> x0=wl_buf_id / 0
align 4
create_dmabuf_buffer:
    cbz x0, .no
    ldr w6, [x0, LinuxWindow.backend]
    cmp w6, LINUX_WIN_WAYLAND
    b.ne .no
    add x0, x0, LinuxWindow.storage
    b wayland.create_dmabuf_buffer
.no:
    mov x0, 0
    ret

// destroy_buffer(x0=LinuxWindow*, w1=wl_buf_id) -> x0=0 / -err
align 4
destroy_buffer:
    cbz x0, .ok
    ldr w2, [x0, LinuxWindow.backend]
    cmp w2, LINUX_WIN_WAYLAND
    b.ne .ok
    add x0, x0, LinuxWindow.storage
    b wayland.destroy_buffer
.ok:
    mov x0, 0
    ret

// present_buffer(x0=LinuxWindow*, w1=wl_buf_id) -> x0=0 / -err
align 4
present_buffer:
    cbz x0, .bad
    ldr w2, [x0, LinuxWindow.backend]
    cmp w2, LINUX_WIN_WAYLAND
    b.ne .bad
    add x0, x0, LinuxWindow.storage
    b wayland.present_buffer
.bad:
    mov x0, -sys.EINVAL
    ret

// track_buffer(x0=LinuxWindow*, w1=slot(0..3), w2=wl_buf_id)
align 4
track_buffer:
    cbz x0, .done
    ldr w3, [x0, LinuxWindow.backend]
    cmp w3, LINUX_WIN_WAYLAND
    b.ne .done
    add x0, x0, LinuxWindow.storage
    b wayland.track_buffer
.done:
    ret

// buffer_busy(x0=LinuxWindow*, w1=slot(0..3)) -> x0=1 if compositor owns buffer, else 0
align 4
buffer_busy:
    cbz x0, .free
    ldr w2, [x0, LinuxWindow.backend]
    cmp w2, LINUX_WIN_WAYLAND
    b.ne .free
    add x0, x0, LinuxWindow.storage
    b wayland.buffer_busy
.free:
    mov x0, 0
    ret

// close(x0=LinuxWindow*) -> x0=0
align 4
close:
    cbz x0, .ok
    ldr w1, [x0, LinuxWindow.backend]
    str wzr, [x0, LinuxWindow.backend]
    add x0, x0, LinuxWindow.storage
    cmp w1, LINUX_WIN_WAYLAND
    b.eq wayland.close
    cmp w1, LINUX_WIN_X11
    b.eq x11c.close
.ok:
    mov x0, 0
    ret

// handle_chrome(x0=LinuxWindow*, x1=wl.LinuxInput*, w2=chrome_h) -> x0 (0/1/2)
align 4
handle_chrome:
    frame save x19, x20, x30, align 16
        cbz x0, .ret0
        cbz x1, .ret0
        mov x19, x0
        mov x20, x1

        ldr w3, [x20, wl.LinuxInput.quit_req]
        cbnz w3, .ret1

        cbz w2, .ret0
        ldr w3, [x20, wl.LinuxInput.mouse_buttons]
        tst w3, 0x100
        b.eq .ret0
        ldr w4, [x20, wl.LinuxInput.mouse_y]
        tbnz w4, 31, .ret0
        cmp w4, w2
        b.hs .ret0

        bic w3, w3, 0x100
        str w3, [x20, wl.LinuxInput.mouse_buttons]

        cmp w4, 32
        b.hs .start_mv
        ldr w5, [x20, wl.LinuxInput.mouse_x]
        ldr w6, [x19, LinuxWindow.width]
        sub w6, w6, 36
        cmp w5, w6
        b.lt .start_mv
        mov w3, 1
        str w3, [x20, wl.LinuxInput.quit_req]
        b .ret1

    .start_mv:
        mov x0, x19
        bl start_move
        mov x0, 2
        b .done
    .ret1:
        mov x0, 1
        b .done
    .ret0:
        mov x0, 0
    .done:
    end
    ret

// check_resize(x0=LinuxWindow*, x1=wl.LinuxInput*, w2=max_w, w3=max_h) -> x0
align 4
check_resize:
    frame save x19, x30, align 16
        cbz x0, .ret0
        cbz x1, .ret0
        ldr w4, [x1, wl.LinuxInput.resized]
        cbz w4, .ret0
        str wzr, [x1, wl.LinuxInput.resized]

        ldr w4, [x1, wl.LinuxInput.client_w]
        ldr w5, [x1, wl.LinuxInput.client_h]
        cmp w4, 128
        b.hs .w_lo
        mov w4, 128
    .w_lo:
        cmp w4, w2
        b.ls .w_hi
        mov w4, w2
    .w_hi:
        cmp w5, 128
        b.hs .h_lo
        mov w5, 128
    .h_lo:
        cmp w5, w3
        b.ls .h_hi
        mov w5, w3
    .h_hi:
        ldr w6, [x0, LinuxWindow.width]
        cmp w4, w6
        b.ne .do_res
        ldr w6, [x0, LinuxWindow.height]
        cmp w5, w6
        b.eq .ret0
    .do_res:
        mov w1, w4
        mov w2, w5
        bl resize
        cbnz x0, .done
        mov x0, 1
        b .done
    .ret0:
        mov x0, 0
    .done:
    end
    ret

end
end
