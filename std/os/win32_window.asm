// std/os/win32_window.asm — Layer 2: Composable Windows Windowing & Input Pump (AArch64)
// Dependencies: Layer 0 (std/abi/win32.asm) only — zero KERNEL32 or graphics-API deps.
// Emits 0 bytes on import. Zero hidden mutable globals (caller owns WinWindow & WinInput).
// Caller emits regions explicitly:
//   .text  -> emit wnd.text
//   IAT    -> emit wnd.iat
//   IDT    -> emit wnd.idt
//   .rdata -> emit wnd.rdata

if_arch aarch64

import "../abi/win32.asm" as w32

// Caller-owned live keyboard, mouse, resize & quit state (288 bytes)
// key_down[256] lives at offset 32..287 (1 byte per Win32 VK code).
struct WinInput
    quit_req:      u32
    resized:       u32
    client_w:      u32
    client_h:      u32
    mouse_x:       i32
    mouse_y:       i32
    mouse_buttons: u32          // bit 0 = LMB, bit 1 = RMB
    _pad0:         u32
end
assert WinInput.SIZE == 32
WIN_INPUT_KEYS_OFF = 32
WIN_INPUT_SIZE     = 288        // 32B header + 256B key_down[256]

// Caller-owned window handle & metadata (32 bytes)
struct WinWindow
    hinst:     u64
    hwnd:      u64
    width:     u32
    height:    u32
    input_ptr: u64
end
assert WinWindow.SIZE == 32

contract win_key_down
    inputs    x0, x1
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

region text, align=16

// win_key_down(x0 = WinInput*, w1 = vk_code) -> w0 = 1 if held down, else 0
align 4
win_key_down:
    and w1, w1, 0xFF
    add x0, x0, WIN_INPUT_KEYS_OFF
    ldrb w0, [x0, x1]
    ret

// win_default_wnd_proc(x0=hwnd, w1=msg, x2=wParam, x3=lParam) -> x0
// Updates attached WinInput* (via GWLP_USERDATA) for keyboard, mouse, resize, and quit.
align 4
win_default_wnd_proc:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // hwnd
    mov w20, w1                 // msg
    mov x21, x2                 // wParam
    mov x22, x3                 // lParam

    // Fetch WinInput* attached to hwnd (may be 0 during WM_CREATE)
    mov x0, x19
    mov w1, w32.GWLP_USERDATA
    adrp x8, iat_GetWindowLongPtrA
    add x8, x8, iat_GetWindowLongPtrA & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x9, x0                  // WinInput* (or 0)

    cmp w20, w32.WM_DESTROY
    b.eq .wp_quit
    cmp w20, w32.WM_KEYDOWN
    b.eq .wp_keydown
    cmp w20, w32.WM_KEYUP
    b.eq .wp_keyup
    cmp w20, w32.WM_MOUSEMOVE
    b.eq .wp_mmove
    cmp w20, w32.WM_LBUTTONDOWN
    b.eq .wp_lbdn
    cmp w20, w32.WM_LBUTTONUP
    b.eq .wp_lbup
    cmp w20, w32.WM_RBUTTONDOWN
    b.eq .wp_rbdn
    cmp w20, w32.WM_RBUTTONUP
    b.eq .wp_rbup
    cmp w20, w32.WM_SIZE
    b.eq .wp_size
    b .wp_def

.wp_keydown:
    cbz x9, .wp_chk_esc
    and w10, w21, 0xFF
    add x11, x9, WIN_INPUT_KEYS_OFF
    mov w12, 1
    strb w12, [x11, x10]
.wp_chk_esc:
    cmp w21, w32.VK_ESCAPE
    b.ne .wp_ret0
.wp_quit:
    cbz x9, .wp_pqm
    mov w10, 1
    str w10, [x9, WinInput.quit_req]
.wp_pqm:
    mov x0, 0
    adrp x8, iat_PostQuitMessage
    add x8, x8, iat_PostQuitMessage & 0xFFF
    ldr x8, [x8]
    blr x8
    b .wp_ret0

.wp_keyup:
    cbz x9, .wp_ret0
    and w10, w21, 0xFF
    add x11, x9, WIN_INPUT_KEYS_OFF
    strb wzr, [x11, x10]
    b .wp_ret0

.wp_mmove:
    cbz x9, .wp_ret0
    sxth w10, w22
    asr w11, w22, 16
    sxth w11, w11
    str w10, [x9, WinInput.mouse_x]
    str w11, [x9, WinInput.mouse_y]
    b .wp_ret0

.wp_lbdn:
    cbz x9, .wp_ret0
    ldr w10, [x9, WinInput.mouse_buttons]
    orr w10, w10, 1
    str w10, [x9, WinInput.mouse_buttons]
    b .wp_ret0

.wp_lbup:
    cbz x9, .wp_ret0
    ldr w10, [x9, WinInput.mouse_buttons]
    and w10, w10, 0xFFFFFFFE
    str w10, [x9, WinInput.mouse_buttons]
    b .wp_ret0

.wp_rbdn:
    cbz x9, .wp_ret0
    ldr w10, [x9, WinInput.mouse_buttons]
    orr w10, w10, 2
    str w10, [x9, WinInput.mouse_buttons]
    b .wp_ret0

.wp_rbup:
    cbz x9, .wp_ret0
    ldr w10, [x9, WinInput.mouse_buttons]
    and w10, w10, 0xFFFFFFFD
    str w10, [x9, WinInput.mouse_buttons]
    b .wp_ret0

.wp_size:
    cbz x9, .wp_ret0
    and w10, w22, 0xFFFF
    lsr w11, w22, 16
    and w11, w11, 0xFFFF
    str w10, [x9, WinInput.client_w]
    str w11, [x9, WinInput.client_h]
    mov w12, 1
    str w12, [x9, WinInput.resized]

.wp_ret0:
    mov x0, 0
    b .wp_done

.wp_def:
    mov x0, x19
    mov w1, w20
    mov x2, x21
    mov x3, x22
    adrp x8, iat_DefWindowProcA
    add x8, x8, iat_DefWindowProcA & 0xFFF
    ldr x8, [x8]
    blr x8

.wp_done:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// win_create(x0=WinWindow*, x1=hinst, x2=cls_cstr, x3=title_cstr,
//            w4=client_w, w5=client_h, w6=show (0/1), x7=WinInput* [optional]) -> x0=hwnd or 0
align 4
win_create:
    sub sp, sp, 224
    stp x29, x30, [sp, 144]     // keep [sp, 0..31] free for CreateWindowExA stack args
    stp x19, x20, [sp, 160]
    stp x21, x22, [sp, 176]
    stp x23, x24, [sp, 192]
    stp x25, x26, [sp, 208]
    add x29, sp, 144

    mov x19, x0                 // WinWindow*
    mov x20, x1                 // hinst
    mov x21, x2                 // cls
    mov x22, x3                 // title
    mov w23, w4                 // client_w
    mov w24, w5                 // client_h
    mov w25, w6                 // show
    mov x26, x7                 // WinInput*

    str x20, [x19, WinWindow.hinst]
    str xzr, [x19, WinWindow.hwnd]
    str w23, [x19, WinWindow.width]
    str w24, [x19, WinWindow.height]
    str x26, [x19, WinWindow.input_ptr]

    // Zero caller's WinInput if provided
    cbz x26, .wc_cls
    mov x9, x26
    mov x10, WIN_INPUT_SIZE
.wc_zi:
    str xzr, [x9], 8
    subs x10, x10, 8
    b.ne .wc_zi
    str w23, [x26, WinInput.client_w]
    str w24, [x26, WinInput.client_h]

.wc_cls:
    // Zero WndClassExA at [sp, 48] (80 bytes)
    add x9, sp, 48
    mov x10, w32.WndClassExA.SIZE
.wc_zc:
    str xzr, [x9], 8
    subs x10, x10, 8
    b.ne .wc_zc

    mov w9, w32.WndClassExA.SIZE
    str w9,  [sp, 48 + w32.WndClassExA.cb_size]
    mov w9, w32.CS_HREDRAW | w32.CS_VREDRAW
    str w9,  [sp, 48 + w32.WndClassExA.style]
    adrp x9, win_default_wnd_proc
    add x9, x9, win_default_wnd_proc & 0xFFF
    str x9,  [sp, 48 + w32.WndClassExA.lpfn_wnd_proc]
    str x20, [sp, 48 + w32.WndClassExA.h_instance]
    str x21, [sp, 48 + w32.WndClassExA.lpsz_class_name]

    // LoadCursorA(NULL, IDC_ARROW)
    mov x0, 0
    mov x1, w32.IDC_ARROW
    adrp x8, iat_LoadCursorA
    add x8, x8, iat_LoadCursorA & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0,  [sp, 48 + w32.WndClassExA.h_cursor]

    add x0, sp, 48
    adrp x8, iat_RegisterClassExA
    add x8, x8, iat_RegisterClassExA & 0xFFF
    ldr x8, [x8]
    blr x8

    // AdjustWindowRect(&rc at [sp, 32], WS_OVERLAPPEDWINDOW, FALSE)
    str wzr, [sp, 32]
    str wzr, [sp, 36]
    str w23, [sp, 40]
    str w24, [sp, 44]
    add x0, sp, 32
    mov w1, w32.WS_OVERLAPPEDWINDOW
    mov x2, 0
    adrp x8, iat_AdjustWindowRect
    add x8, x8, iat_AdjustWindowRect & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr w6, [sp, 40]
    ldr w9, [sp, 32]
    sub w6, w6, w9              // full width
    ldr w7, [sp, 44]
    ldr w9, [sp, 36]
    sub w7, w7, w9              // full height

    str xzr, [sp, 0]
    str xzr, [sp, 8]
    str x20, [sp, 16]
    str xzr, [sp, 24]
    mov x0, 0
    mov x1, x21
    mov x2, x22
    mov w3, w32.WS_OVERLAPPEDWINDOW
    mov w4, w32.CW_USEDEFAULT
    mov w5, w32.CW_USEDEFAULT
    adrp x8, iat_CreateWindowExA
    add x8, x8, iat_CreateWindowExA & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, WinWindow.hwnd]
    cbz x0, .wc_ret

    // Attach WinInput* via SetWindowLongPtrA(hwnd, GWLP_USERDATA, input_ptr)
    cbz x26, .wc_show
    mov w1, w32.GWLP_USERDATA
    mov x2, x26
    adrp x8, iat_SetWindowLongPtrA
    add x8, x8, iat_SetWindowLongPtrA & 0xFFF
    ldr x8, [x8]
    blr x8

.wc_show:
    cbz w25, .wc_ok
    ldr x0, [x19, WinWindow.hwnd]
    mov w1, w32.SW_SHOW
    adrp x8, iat_ShowWindow
    add x8, x8, iat_ShowWindow & 0xFFF
    ldr x8, [x8]
    blr x8
.wc_ok:
    ldr x0, [x19, WinWindow.hwnd]
.wc_ret:
    ldp x25, x26, [sp, 208]
    ldp x23, x24, [sp, 192]
    ldp x21, x22, [sp, 176]
    ldp x19, x20, [sp, 160]
    ldp x29, x30, [sp, 144]
    add sp, sp, 224
    ret

// win_poll_events(x0 = WinWindow*) -> w0 = 1 (continue running) or 0 (quit requested)
align 4
win_poll_events:
    stp x29, x30, [sp, -80]!
    str x19, [sp, 16]
    mov x19, x0                 // WinWindow*
.wpe_lp:
    add x0, sp, 32              // Msg (48B)
    mov x1, 0
    mov w2, 0
    mov w3, 0
    mov w4, w32.PM_REMOVE
    adrp x8, iat_PeekMessageA
    add x8, x8, iat_PeekMessageA & 0xFFF
    ldr x8, [x8]
    blr x8
    cbz w0, .wpe_chk_in
    ldr w9, [sp, 32 + w32.Msg.message]
    cmp w9, w32.WM_QUIT
    b.eq .wpe_quit
    add x0, sp, 32
    adrp x8, iat_TranslateMessage
    add x8, x8, iat_TranslateMessage & 0xFFF
    ldr x8, [x8]
    blr x8
    add x0, sp, 32
    adrp x8, iat_DispatchMessageA
    add x8, x8, iat_DispatchMessageA & 0xFFF
    ldr x8, [x8]
    blr x8
    b .wpe_lp
.wpe_chk_in:
    ldr x9, [x19, WinWindow.input_ptr]
    cbz x9, .wpe_run
    ldr w10, [x9, WinInput.quit_req]
    cbnz w10, .wpe_quit
.wpe_run:
    mov w0, 1
    b .wpe_ret
.wpe_quit:
    mov w0, 0
.wpe_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

end

// ---- Composable PE32+ Import Regions for USER32.dll ----
region iat, align=8
iat_u32_start:
iat_RegisterClassExA:  qword hn_RegisterClassExA
iat_AdjustWindowRect:  qword hn_AdjustWindowRect
iat_CreateWindowExA:   qword hn_CreateWindowExA
iat_ShowWindow:        qword hn_ShowWindow
iat_PeekMessageA:      qword hn_PeekMessageA
iat_TranslateMessage:  qword hn_TranslateMessage
iat_DispatchMessageA:  qword hn_DispatchMessageA
iat_DefWindowProcA:    qword hn_DefWindowProcA
iat_PostQuitMessage:   qword hn_PostQuitMessage
iat_SetWindowLongPtrA: qword hn_SetWindowLongPtrA
iat_GetWindowLongPtrA: qword hn_GetWindowLongPtrA
iat_LoadCursorA:       qword hn_LoadCursorA
                       qword 0
end

region idt, align=4
    dword ilt_u32, 0, 0, dll_u32, iat_u32_start
end

region rdata, align=8
align 8
ilt_u32:
    qword hn_RegisterClassExA, hn_AdjustWindowRect, hn_CreateWindowExA
    qword hn_ShowWindow, hn_PeekMessageA, hn_TranslateMessage
    qword hn_DispatchMessageA, hn_DefWindowProcA, hn_PostQuitMessage
    qword hn_SetWindowLongPtrA, hn_GetWindowLongPtrA, hn_LoadCursorA, 0

dll_u32: byte "USER32.dll", 0

align 2
hn_RegisterClassExA:  word 0
    byte "RegisterClassExA", 0
align 2
hn_AdjustWindowRect:  word 0
    byte "AdjustWindowRect", 0
align 2
hn_CreateWindowExA:   word 0
    byte "CreateWindowExA", 0
align 2
hn_ShowWindow:        word 0
    byte "ShowWindow", 0
align 2
hn_PeekMessageA:      word 0
    byte "PeekMessageA", 0
align 2
hn_TranslateMessage:  word 0
    byte "TranslateMessage", 0
align 2
hn_DispatchMessageA:  word 0
    byte "DispatchMessageA", 0
align 2
hn_DefWindowProcA:    word 0
    byte "DefWindowProcA", 0
align 2
hn_PostQuitMessage:   word 0
    byte "PostQuitMessage", 0
align 2
hn_SetWindowLongPtrA: word 0
    byte "SetWindowLongPtrA", 0
align 2
hn_GetWindowLongPtrA: word 0
    byte "GetWindowLongPtrA", 0
align 2
hn_LoadCursorA:       word 0
    byte "LoadCursorA", 0
end

end
