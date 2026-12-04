// std/os/win32_csd.asm — Layer 2: Dual-Arch Win32 DWM CSD, Backdrop Blur & DIB Present Backend
// Targets: `win64_x64` (AMD64) & `win64_a64` (ARM64).
// Dependencies: Layer 0 (std/abi/win32.asm, std/abi/window.asm).
// Zero hidden mutable globals; 0 bytes emitted on import; leaves legacy std/os/win32_window.asm untouched.
// Uses caller-provided Win32CsdProcs* function table (runtime-resolved or statically populated)
// so dwmapi.dll is gracefully optional on Win10/Wine and all call boundaries are statically contract-proven.

import "../abi/win32.asm" as w32
import "../abi/window.asm" as wabi

if_arch x86
    bits 64
end

// Caller-owned Win32 CSD backend state (64 bytes, embedded inside Window.backend_storage)
struct Win32CsdState, layout=c
    hwnd:        u64            // +0  Win32 HWND (0 if closed)
    procs:       u64            // +8  const Win32CsdProcs*
    hcursor:     u64            // +16 cached active HCURSOR (for WM_SETCURSOR)
    width:       u32            // +24 client width px
    height:      u32            // +28 client height px
    state:       u32            // +32 WIN_STATE_* bitmask
    blur_active: u32            // +36 1 if DWM Mica/Acrylic succeeded & usable
    titlebar_h:  u32            // +40 CSD titlebar height px
    border_px:   u32            // +44 CSD resize border width px
    cfg_flags:   u32            // +48 saved WIN_CFG_*
    backdrop:    u32            // +52 requested WIN_BLUR_*
    _pad0:       u64            // +56
end
assert Win32CsdState.SIZE == 64
assert Win32CsdState.hwnd == 0
assert Win32CsdState.procs == 8
assert Win32CsdState.hcursor == 16
assert Win32CsdState.state == 32
assert Win32CsdState.blur_active == 36

if_abi win64

// ---- Typed Win64 Callback Contracts (0/1/2/4/12 args) ----
contract cb_w32_0
    callback
    inputs    none
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract cb_w32_1
    callback
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract cb_w32_2
    callback
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract cb_w32_4
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

// ---- Public Win32 CSD Backend Contracts (all <= 4 GP args!) ----
contract win32_csd_enable_dwm
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 128
    stack_net 0
end

contract win32_csd_op
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 112
    stack_net 0
end

contract win32_csd_set_title
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 96
    stack_net 0
end

contract win32_csd_present_dib
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 256
    stack_net 0
end

contract win32_csd_pump
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 192
    stack_net 0
end

contract win32_csd_close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 96
    stack_net 0
end

region text, align=16

// win32_csd_enable_dwm(arg0=Win32CsdState*, arg1=cfg_flags, arg2=backdrop) -> ret0=blur_active (0|1)
// Applies Windows 10/11 DWM immersive dark mode, rounded corners, Mica/Acrylic system backdrop,
// and DwmExtendFrameIntoClientArea. Soft non-fatal fallback if dwmapi.dll procs are absent or fail.
win32_csd_enable_dwm:
if_arch x86_64
    frame save rbx, rsi, rdi, r12, locals(attr_val: u32, _p0: u32, margins: w32.Margins), outargs 32, align 16
                mov rbx, rcx                            // csd
                mov r12d, edx                           // cfg_flags
                mov esi, r8d                            // backdrop
                xor eax, eax
                test rbx, rbx
                jz .dwm_done_x64
                mov rdi, [rbx + Win32CsdState.procs]
                test rdi, rdi
                jz .dwm_done_x64
                mov rax, [rbx + Win32CsdState.hwnd]
                test rax, rax
                jz .dwm_done_x64

                xor eax, eax
                mov [rbx + Win32CsdState.blur_active], eax

                // 1. Optional DWMWA_USE_IMMERSIVE_DARK_MODE (20)
                mov rax, [rdi + w32.Win32CsdProcs.dwm_set_window_attr]
                test rax, rax
                jz .dwm_margins_x64
                test r12d, wabi.WIN_CFG_DARK_MODE
                jz .dwm_round_x64
                mov dword [rsp + frame.attr_val], 1
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, w32.DWMWA_USE_IMMERSIVE_DARK_MODE
                lea r8, [rsp + frame.attr_val]
                mov r9d, 4
                call rax                                // advise:contract cb_w32_4

            .dwm_round_x64:
                // 2. DWMWA_WINDOW_CORNER_PREFERENCE (33) = DWMWCP_ROUND (2)
                mov dword [rsp + frame.attr_val], w32.DWMWCP_ROUND
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, w32.DWMWA_WINDOW_CORNER_PREFERENCE
                lea r8, [rsp + frame.attr_val]
                mov r9d, 4
                mov rax, [rdi + w32.Win32CsdProcs.dwm_set_window_attr]
                call rax                                // advise:contract cb_w32_4

                // 3. Optional DWMWA_SYSTEMBACKDROP_TYPE (38)
                test esi, esi
                jz .dwm_margins_x64
                mov eax, w32.DWMSBT_TRANSIENTWINDOW
                cmp esi, wabi.WIN_BLUR_MICA
                jne .dwm_chk_tab_x64
                mov eax, w32.DWMSBT_MAINWINDOW
                jmp .dwm_apply_bd_x64
            .dwm_chk_tab_x64:
                cmp esi, wabi.WIN_BLUR_TABBED
                jne .dwm_apply_bd_x64
                mov eax, w32.DWMSBT_TABBEDWINDOW
            .dwm_apply_bd_x64:
                mov [rsp + frame.attr_val], eax
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, w32.DWMWA_SYSTEMBACKDROP_TYPE
                lea r8, [rsp + frame.attr_val]
                mov r9d, 4
                mov rax, [rdi + w32.Win32CsdProcs.dwm_set_window_attr]
                call rax                                // advise:contract cb_w32_4
                test eax, eax
                js .dwm_margins_x64                     // HRESULT < 0 -> soft fallback (no blur)
                mov dword [rbx + Win32CsdState.blur_active], 1

            .dwm_margins_x64:
                // 4. DwmExtendFrameIntoClientArea: {-1,-1,-1,-1} if blur active, else {0,0,1,0}
                mov rax, [rdi + w32.Win32CsdProcs.dwm_extend_frame]
                test rax, rax
                jz .dwm_ret_x64
                cmp dword [rbx + Win32CsdState.blur_active], 0
                je .dwm_opaque_m_x64
                mov dword [rsp + frame.margins + 0], -1
                mov dword [rsp + frame.margins + 4], -1
                mov dword [rsp + frame.margins + 8], -1
                mov dword [rsp + frame.margins + 12], -1
                jmp .dwm_call_ext_x64
            .dwm_opaque_m_x64:
                mov dword [rsp + frame.margins + 0], 0
                mov dword [rsp + frame.margins + 4], 0
                mov dword [rsp + frame.margins + 8], 1
                mov dword [rsp + frame.margins + 12], 0
            .dwm_call_ext_x64:
                mov rcx, [rbx + Win32CsdState.hwnd]
                lea rdx, [rsp + frame.margins]
                call rax                                // advise:contract cb_w32_2
                test eax, eax
                jns .dwm_ret_x64
                mov dword [rbx + Win32CsdState.blur_active], 0

            .dwm_ret_x64:
                mov eax, [rbx + Win32CsdState.blur_active]
            .dwm_done_x64:
            end
            ret
        elseif_arch aarch64
            frame save x30, x19, x20, x21, x22, locals(attr_val: u32, _p0: u32, margins: w32.Margins), align 16
                mov x19, x0                             // csd
                mov w21, w1                             // cfg_flags
                mov w22, w2                             // backdrop
                mov x0, 0
                cbz x19, .dwm_done_a64
                ldr x20, [x19, Win32CsdState.procs]
                cbz x20, .dwm_done_a64
                ldr x9, [x19, Win32CsdState.hwnd]
                cbz x9, .dwm_done_a64

                str wzr, [x19, Win32CsdState.blur_active]

                ldr x9, [x20, w32.Win32CsdProcs.dwm_set_window_attr]
                cbz x9, .dwm_margins_a64
                tst w21, wabi.WIN_CFG_DARK_MODE
                b.eq .dwm_round_a64
                mov w10, 1
                str w10, [sp, frame.attr_val]
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w32.DWMWA_USE_IMMERSIVE_DARK_MODE
                add x2, sp, frame.attr_val
                mov w3, 4
                blr x9                                  // advise:contract cb_w32_4

            .dwm_round_a64:
                mov w10, w32.DWMWCP_ROUND
                str w10, [sp, frame.attr_val]
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w32.DWMWA_WINDOW_CORNER_PREFERENCE
                add x2, sp, frame.attr_val
                mov w3, 4
                ldr x9, [x20, w32.Win32CsdProcs.dwm_set_window_attr]
                blr x9                                  // advise:contract cb_w32_4

                cbz w22, .dwm_margins_a64
                mov w10, w32.DWMSBT_TRANSIENTWINDOW
                cmp w22, wabi.WIN_BLUR_MICA
                b.ne .dwm_chk_tab_a64
                mov w10, w32.DWMSBT_MAINWINDOW
                b .dwm_apply_bd_a64
            .dwm_chk_tab_a64:
                cmp w22, wabi.WIN_BLUR_TABBED
                b.ne .dwm_apply_bd_a64
                mov w10, w32.DWMSBT_TABBEDWINDOW
            .dwm_apply_bd_a64:
                str w10, [sp, frame.attr_val]
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w32.DWMWA_SYSTEMBACKDROP_TYPE
                add x2, sp, frame.attr_val
                mov w3, 4
                ldr x9, [x20, w32.Win32CsdProcs.dwm_set_window_attr]
                blr x9                                  // advise:contract cb_w32_4
                tbnz w0, 31, .dwm_margins_a64
                mov w10, 1
                str w10, [x19, Win32CsdState.blur_active]

            .dwm_margins_a64:
                ldr x9, [x20, w32.Win32CsdProcs.dwm_extend_frame]
                cbz x9, .dwm_ret_a64
                ldr w10, [x19, Win32CsdState.blur_active]
                cbz w10, .dwm_opaque_m_a64
                mov w10, -1
                str w10, [sp, frame.margins + 0]
                str w10, [sp, frame.margins + 4]
                str w10, [sp, frame.margins + 8]
                str w10, [sp, frame.margins + 12]
                b .dwm_call_ext_a64
            .dwm_opaque_m_a64:
                str wzr, [sp, frame.margins + 0]
                str wzr, [sp, frame.margins + 4]
                mov w10, 1
                str w10, [sp, frame.margins + 8]
                str wzr, [sp, frame.margins + 12]
            .dwm_call_ext_a64:
                ldr x0, [x19, Win32CsdState.hwnd]
                add x1, sp, frame.margins
                blr x9                                  // advise:contract cb_w32_2
                tbz w0, 31, .dwm_ret_a64
                str wzr, [x19, Win32CsdState.blur_active]

            .dwm_ret_a64:
                ldr w0, [x19, Win32CsdState.blur_active]
            .dwm_done_a64:
            end
            ret
end

// win32_csd_op(arg0=Win32CsdState*, arg1=WIN_OP_*, arg2=arg) -> ret0=WIN_OK / negative error
win32_csd_op:
if_arch x86_64
    frame save rbx, rsi, rdi, r12, outargs 32, align 16
                mov rbx, rcx                            // csd
                mov esi, edx                            // op
                mov r12d, r8d                           // arg
                mov rax, wabi.WIN_EINVAL
                test rbx, rbx
                jz .op_done_x64
                mov rdi, [rbx + Win32CsdState.procs]
                test rdi, rdi
                jz .op_done_x64
                mov rax, wabi.WIN_ECLOSED
                cmp qword [rbx + Win32CsdState.hwnd], 0
                je .op_done_x64

                cmp esi, wabi.WIN_OP_START_MOVE
                je .op_move_x64
                cmp esi, wabi.WIN_OP_START_RESIZE
                je .op_resize_x64
                cmp esi, wabi.WIN_OP_MINIMIZE
                je .op_min_x64
                cmp esi, wabi.WIN_OP_TOGGLE_MAX
                je .op_max_x64
                cmp esi, wabi.WIN_OP_SET_CURSOR
                je .op_cur_x64
                mov rax, wabi.WIN_EINVAL
                jmp .op_done_x64

            .op_move_x64:
                mov rax, [rdi + w32.Win32CsdProcs.release_capture]
                test rax, rax
                jz .op_move_send_x64
                call rax                                // advise:contract cb_w32_0
            .op_move_send_x64:
                mov rax, [rdi + w32.Win32CsdProcs.send_message_a]
                test rax, rax
                jz .op_unsup_x64
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, w32.WM_SYSCOMMAND
                mov r8d, w32.SC_MOVE | 2
                xor r9d, r9d
                call rax                                // advise:contract cb_w32_4
                xor eax, eax
                jmp .op_done_x64

            .op_resize_x64:
                // Map EDGE_* -> WMSZ_* (1..8)
                xor eax, eax
                cmp r12d, wabi.EDGE_LEFT
                jne .rs1_x64
                mov eax, w32.WMSZ_LEFT
                jmp .rs_go_x64
            .rs1_x64:
                cmp r12d, wabi.EDGE_RIGHT
                jne .rs2_x64
                mov eax, w32.WMSZ_RIGHT
                jmp .rs_go_x64
            .rs2_x64:
                cmp r12d, wabi.EDGE_TOP
                jne .rs3_x64
                mov eax, w32.WMSZ_TOP
                jmp .rs_go_x64
            .rs3_x64:
                cmp r12d, wabi.EDGE_TOP_LEFT
                jne .rs4_x64
                mov eax, w32.WMSZ_TOPLEFT
                jmp .rs_go_x64
            .rs4_x64:
                cmp r12d, wabi.EDGE_TOP_RIGHT
                jne .rs5_x64
                mov eax, w32.WMSZ_TOPRIGHT
                jmp .rs_go_x64
            .rs5_x64:
                cmp r12d, wabi.EDGE_BOTTOM
                jne .rs6_x64
                mov eax, w32.WMSZ_BOTTOM
                jmp .rs_go_x64
            .rs6_x64:
                cmp r12d, wabi.EDGE_BOTTOM_LEFT
                jne .rs7_x64
                mov eax, w32.WMSZ_BOTTOMLEFT
                jmp .rs_go_x64
            .rs7_x64:
                cmp r12d, wabi.EDGE_BOTTOM_RIGHT
                jne .op_inval_x64
                mov eax, w32.WMSZ_BOTTOMRIGHT
            .rs_go_x64:
                mov r12d, eax
                or r12d, w32.SC_SIZE
                mov rax, [rdi + w32.Win32CsdProcs.release_capture]
                test rax, rax
                jz .rs_send_x64
                call rax                                // advise:contract cb_w32_0
            .rs_send_x64:
                mov rax, [rdi + w32.Win32CsdProcs.send_message_a]
                test rax, rax
                jz .op_unsup_x64
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, w32.WM_SYSCOMMAND
                mov r8d, r12d
                xor r9d, r9d
                call rax                                // advise:contract cb_w32_4
                xor eax, eax
                jmp .op_done_x64

            .op_min_x64:
                mov rax, [rdi + w32.Win32CsdProcs.show_window]
                test rax, rax
                jz .op_unsup_x64
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, w32.SW_MINIMIZE
                call rax                                // advise:contract cb_w32_2
                xor eax, eax
                jmp .op_done_x64

            .op_max_x64:
                mov rax, [rdi + w32.Win32CsdProcs.show_window]
                test rax, rax
                jz .op_unsup_x64
                mov r12d, w32.SW_MAXIMIZE
                mov rax, [rdi + w32.Win32CsdProcs.is_zoomed]
                test rax, rax
                jz .max_call_x64
                mov rcx, [rbx + Win32CsdState.hwnd]
                call rax                                // advise:contract cb_w32_1
                test eax, eax
                jz .max_call_x64
                mov r12d, w32.SW_RESTORE
            .max_call_x64:
                mov rax, [rdi + w32.Win32CsdProcs.show_window]
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov edx, r12d
                call rax                                // advise:contract cb_w32_2
                xor eax, eax
                jmp .op_done_x64

            .op_cur_x64:
                cmp r12d, wabi.CURSOR_SHAPE_COUNT
                jae .op_inval_x64
                mov edx, w32.IDC_ARROW
                cmp r12d, wabi.CURSOR_SHAPE_TEXT
                jne .c1_x64
                mov edx, w32.IDC_IBEAM
                jmp .c_load_x64
            .c1_x64:
                cmp r12d, wabi.CURSOR_SHAPE_POINTER
                jne .c2_x64
                mov edx, w32.IDC_HAND
                jmp .c_load_x64
            .c2_x64:
                cmp r12d, wabi.CURSOR_SHAPE_EW
                jne .c3_x64
                mov edx, w32.IDC_SIZEWE
                jmp .c_load_x64
            .c3_x64:
                cmp r12d, wabi.CURSOR_SHAPE_NS
                jne .c4_x64
                mov edx, w32.IDC_SIZENS
                jmp .c_load_x64
            .c4_x64:
                cmp r12d, wabi.CURSOR_SHAPE_NWSE
                jne .c5_x64
                mov edx, w32.IDC_SIZENWSE
                jmp .c_load_x64
            .c5_x64:
                cmp r12d, wabi.CURSOR_SHAPE_NESW
                jne .c_load_x64
                mov edx, w32.IDC_SIZENESW
            .c_load_x64:
                mov rax, [rdi + w32.Win32CsdProcs.load_cursor_a]
                test rax, rax
                jz .op_unsup_x64
                xor ecx, ecx
                call rax                                // advise:contract cb_w32_2
                mov [rbx + Win32CsdState.hcursor], rax
                mov rcx, rax
                mov rax, [rdi + w32.Win32CsdProcs.set_cursor]
                test rax, rax
                jz .op_ok_x64
                call rax                                // advise:contract cb_w32_1
            .op_ok_x64:
                xor eax, eax
                jmp .op_done_x64

            .op_inval_x64:
                mov rax, wabi.WIN_EINVAL
                jmp .op_done_x64
            .op_unsup_x64:
                mov rax, wabi.WIN_EUNSUPPORTED
            .op_done_x64:
            end
            ret
        elseif_arch aarch64
            frame save x30, x19, x20, x21, x22, align 16
                mov x19, x0                             // csd
                mov w21, w1                             // op
                mov w22, w2                             // arg
                mov x0, wabi.WIN_EINVAL
                cbz x19, .op_done_a64
                ldr x20, [x19, Win32CsdState.procs]
                cbz x20, .op_done_a64
                mov x0, wabi.WIN_ECLOSED
                ldr x9, [x19, Win32CsdState.hwnd]
                cbz x9, .op_done_a64

                cmp w21, wabi.WIN_OP_START_MOVE
                b.eq .op_move_a64
                cmp w21, wabi.WIN_OP_START_RESIZE
                b.eq .op_resize_a64
                cmp w21, wabi.WIN_OP_MINIMIZE
                b.eq .op_min_a64
                cmp w21, wabi.WIN_OP_TOGGLE_MAX
                b.eq .op_max_a64
                cmp w21, wabi.WIN_OP_SET_CURSOR
                b.eq .op_cur_a64
                mov x0, wabi.WIN_EINVAL
                b .op_done_a64

            .op_move_a64:
                ldr x9, [x20, w32.Win32CsdProcs.release_capture]
                cbz x9, .op_move_send_a64
                blr x9                                  // advise:contract cb_w32_0
            .op_move_send_a64:
                ldr x9, [x20, w32.Win32CsdProcs.send_message_a]
                cbz x9, .op_unsup_a64
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w32.WM_SYSCOMMAND
                mov w2, w32.SC_MOVE | 2
                mov x3, 0
                blr x9                                  // advise:contract cb_w32_4
                mov x0, 0
                b .op_done_a64

            .op_resize_a64:
                mov w9, 0
                cmp w22, wabi.EDGE_LEFT
                b.ne .rs1_a64
                mov w9, w32.WMSZ_LEFT
                b .rs_go_a64
            .rs1_a64:
                cmp w22, wabi.EDGE_RIGHT
                b.ne .rs2_a64
                mov w9, w32.WMSZ_RIGHT
                b .rs_go_a64
            .rs2_a64:
                cmp w22, wabi.EDGE_TOP
                b.ne .rs3_a64
                mov w9, w32.WMSZ_TOP
                b .rs_go_a64
            .rs3_a64:
                cmp w22, wabi.EDGE_TOP_LEFT
                b.ne .rs4_a64
                mov w9, w32.WMSZ_TOPLEFT
                b .rs_go_a64
            .rs4_a64:
                cmp w22, wabi.EDGE_TOP_RIGHT
                b.ne .rs5_a64
                mov w9, w32.WMSZ_TOPRIGHT
                b .rs_go_a64
            .rs5_a64:
                cmp w22, wabi.EDGE_BOTTOM
                b.ne .rs6_a64
                mov w9, w32.WMSZ_BOTTOM
                b .rs_go_a64
            .rs6_a64:
                cmp w22, wabi.EDGE_BOTTOM_LEFT
                b.ne .rs7_a64
                mov w9, w32.WMSZ_BOTTOMLEFT
                b .rs_go_a64
            .rs7_a64:
                cmp w22, wabi.EDGE_BOTTOM_RIGHT
                b.ne .op_inval_a64
                mov w9, w32.WMSZ_BOTTOMRIGHT
            .rs_go_a64:
                mov w10, w32.SC_SIZE
                orr w22, w9, w10
                ldr x9, [x20, w32.Win32CsdProcs.release_capture]
                cbz x9, .rs_send_a64
                blr x9                                  // advise:contract cb_w32_0
            .rs_send_a64:
                ldr x9, [x20, w32.Win32CsdProcs.send_message_a]
                cbz x9, .op_unsup_a64
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w32.WM_SYSCOMMAND
                mov w2, w22
                mov x3, 0
                blr x9                                  // advise:contract cb_w32_4
                mov x0, 0
                b .op_done_a64

            .op_min_a64:
                ldr x9, [x20, w32.Win32CsdProcs.show_window]
                cbz x9, .op_unsup_a64
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w32.SW_MINIMIZE
                blr x9                                  // advise:contract cb_w32_2
                mov x0, 0
                b .op_done_a64

            .op_max_a64:
                ldr x9, [x20, w32.Win32CsdProcs.show_window]
                cbz x9, .op_unsup_a64
                mov w22, w32.SW_MAXIMIZE
                ldr x9, [x20, w32.Win32CsdProcs.is_zoomed]
                cbz x9, .max_call_a64
                ldr x0, [x19, Win32CsdState.hwnd]
                blr x9                                  // advise:contract cb_w32_1
                cbz w0, .max_call_a64
                mov w22, w32.SW_RESTORE
            .max_call_a64:
                ldr x9, [x20, w32.Win32CsdProcs.show_window]
                ldr x0, [x19, Win32CsdState.hwnd]
                mov w1, w22
                blr x9                                  // advise:contract cb_w32_2
                mov x0, 0
                b .op_done_a64

            .op_cur_a64:
                cmp w22, wabi.CURSOR_SHAPE_COUNT
                b.hs .op_inval_a64
                mov w1, w32.IDC_ARROW
                cmp w22, wabi.CURSOR_SHAPE_TEXT
                b.ne .c1_a64
                mov w1, w32.IDC_IBEAM
                b .c_load_a64
            .c1_a64:
                cmp w22, wabi.CURSOR_SHAPE_POINTER
                b.ne .c2_a64
                mov w1, w32.IDC_HAND
                b .c_load_a64
            .c2_a64:
                cmp w22, wabi.CURSOR_SHAPE_EW
                b.ne .c3_a64
                mov w1, w32.IDC_SIZEWE
                b .c_load_a64
            .c3_a64:
                cmp w22, wabi.CURSOR_SHAPE_NS
                b.ne .c4_a64
                mov w1, w32.IDC_SIZENS
                b .c_load_a64
            .c4_a64:
                cmp w22, wabi.CURSOR_SHAPE_NWSE
                b.ne .c5_a64
                mov w1, w32.IDC_SIZENWSE
                b .c_load_a64
            .c5_a64:
                cmp w22, wabi.CURSOR_SHAPE_NESW
                b.ne .c_load_a64
                mov w1, w32.IDC_SIZENESW
            .c_load_a64:
                ldr x9, [x20, w32.Win32CsdProcs.load_cursor_a]
                cbz x9, .op_unsup_a64
                mov x0, 0
                blr x9                                  // advise:contract cb_w32_2
                str x0, [x19, Win32CsdState.hcursor]
                ldr x9, [x20, w32.Win32CsdProcs.set_cursor]
                cbz x9, .op_ok_a64
                blr x9                                  // advise:contract cb_w32_1
            .op_ok_a64:
                mov x0, 0
                b .op_done_a64

            .op_inval_a64:
                mov x0, wabi.WIN_EINVAL
                b .op_done_a64
            .op_unsup_a64:
                mov x0, wabi.WIN_EUNSUPPORTED
            .op_done_a64:
            end
            ret
end

// win32_csd_set_title(arg0=Win32CsdState*, arg1=title_utf8_z) -> ret0=WIN_OK / negative error
win32_csd_set_title:
if_arch x86_64
    frame save rbx, rsi, outargs 32, align 16
                mov rbx, rcx
                mov rsi, rdx
                mov rax, wabi.WIN_EINVAL
                test rbx, rbx
                jz .st_done_x64
                test rsi, rsi
                jz .st_done_x64
                mov rax, wabi.WIN_ECLOSED
                mov rcx, [rbx + Win32CsdState.hwnd]
                test rcx, rcx
                jz .st_done_x64
                mov rax, [rbx + Win32CsdState.procs]
                test rax, rax
                jz .st_unsup_x64
                mov rax, [rax + w32.Win32CsdProcs.set_window_text_a]
                test rax, rax
                jz .st_unsup_x64
                mov rdx, rsi
                call rax                                // advise:contract cb_w32_2
                xor eax, eax
                jmp .st_done_x64
            .st_unsup_x64:
                mov rax, wabi.WIN_EUNSUPPORTED
            .st_done_x64:
            end
            ret
        elseif_arch aarch64
            frame save x30, x19, x20, align 16
                mov x19, x0
                mov x20, x1
                mov x0, wabi.WIN_EINVAL
                cbz x19, .st_done_a64
                cbz x20, .st_done_a64
                mov x0, wabi.WIN_ECLOSED
                ldr x9, [x19, Win32CsdState.hwnd]
                cbz x9, .st_done_a64
                ldr x10, [x19, Win32CsdState.procs]
                cbz x10, .st_unsup_a64
                ldr x10, [x10, w32.Win32CsdProcs.set_window_text_a]
                cbz x10, .st_unsup_a64
                mov x0, x9
                mov x1, x20
                blr x10                                 // advise:contract cb_w32_2
                mov x0, 0
                b .st_done_a64
            .st_unsup_a64:
                mov x0, wabi.WIN_EUNSUPPORTED
            .st_done_a64:
            end
            ret
end

// win32_csd_present_dib(arg0=Win32CsdState*, arg1=const Surface*, arg2=const DamageRect*_or_0) -> ret0=WIN_OK / err
// Presents top-down 0xAARRGGBB pixels via top-down 32bpp BITMAPINFOHEADER + SetDIBitsToDevice.
win32_csd_present_dib:
if_arch x86_64
    frame save rbx, rsi, rdi, r12, r13, locals(bmi: w32.BitmapInfoHeader), outargs 96, align 16
                mov rbx, rcx                            // csd
                mov rsi, rdx                            // surface
                mov rax, wabi.WIN_EINVAL
                test rbx, rbx
                jz .pr_done_x64
                test rsi, rsi
                jz .pr_done_x64
                mov rdi, [rbx + Win32CsdState.procs]
                test rdi, rdi
                jz .pr_unsup_x64
                cmp qword [rbx + Win32CsdState.hwnd], 0
                je .pr_closed_x64
                cmp qword [rdi + w32.Win32CsdProcs.get_dc], 0
                je .pr_unsup_x64
                cmp qword [rdi + w32.Win32CsdProcs.set_di_bits_to_device], 0
                je .pr_unsup_x64

                // Validate tight 32bpp surface (SetDIBitsToDevice expects stride == w * 4)
                mov r12d, [rsi + wabi.Surface.width]
                mov r13d, [rsi + wabi.Surface.height]
                test r12d, r12d
                jz .pr_inval_x64
                test r13d, r13d
                jz .pr_inval_x64
                mov eax, r12d
                shl eax, 2
                cmp eax, [rsi + wabi.Surface.stride_bytes]
                jne .pr_inval_x64
                cmp qword [rsi + wabi.Surface.pixels], 0
                je .pr_inval_x64

                // Acquire HDC
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov rax, [rdi + w32.Win32CsdProcs.get_dc]
                call rax                                // advise:contract cb_w32_1
                test rax, rax
                jz .pr_io_x64
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_size], w32.BitmapInfoHeader.SIZE
                mov [rsp + frame.bmi + w32.BitmapInfoHeader.bi_width], r12d
                mov ecx, r13d
                neg ecx
                mov [rsp + frame.bmi + w32.BitmapInfoHeader.bi_height], ecx
                mov word [rsp + frame.bmi + w32.BitmapInfoHeader.bi_planes], 1
                mov word [rsp + frame.bmi + w32.BitmapInfoHeader.bi_bit_count], 32
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_compression], w32.BI_RGB
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_size_image], 0
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_x_pels], 0
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_y_pels], 0
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_clr_used], 0
                mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_clr_important], 0

                // SetDIBitsToDevice(hdc, 0, 0, w, h, 0, 0, 0, h, pixels, &bmi, DIB_RGB_COLORS)
                // Save hdc in r12 (width already in bmi!), preserve csd in rbx!
                mov rcx, rax                            // arg0 = hdc
                mov eax, r12d                           // w
                mov r12, rcx                            // save hdc in r12
                xor edx, edx                            // arg1 = xDest = 0
                xor r8d, r8d                            // arg2 = yDest = 0
                mov r9d, eax                            // arg3 = w
                mov [rsp + 32], r13                     // arg4 = h
                mov qword [rsp + 40], 0                 // arg5 = xSrc
                mov qword [rsp + 48], 0                 // arg6 = ySrc
                mov qword [rsp + 56], 0                 // arg7 = startScan
                mov [rsp + 64], r13                     // arg8 = cLines = h
                mov rax, [rsi + wabi.Surface.pixels]
                mov [rsp + 72], rax                     // arg9 = lpvBits
                lea rax, [rsp + frame.bmi]
                mov [rsp + 80], rax                     // arg10 = lpbmi
                mov qword [rsp + 88], w32.DIB_RGB_COLORS // arg11 = colorUse
                mov rax, [rdi + w32.Win32CsdProcs.set_di_bits_to_device]
                call rax                                // advise:contract cb_w32_4
                // ReleaseDC(hwnd, hdc)
                mov rax, [rdi + w32.Win32CsdProcs.release_dc]
                test rax, rax
                jz .pr_ok_x64
                mov rcx, [rbx + Win32CsdState.hwnd]
                mov rdx, r12
                call rax                                // advise:contract cb_w32_2
            .pr_ok_x64:
                xor eax, eax
                jmp .pr_done_x64
            .pr_inval_x64:
                mov rax, wabi.WIN_EINVAL
                jmp .pr_done_x64
            .pr_closed_x64:
                mov rax, wabi.WIN_ECLOSED
                jmp .pr_done_x64
            .pr_unsup_x64:
                mov rax, wabi.WIN_EUNSUPPORTED
                jmp .pr_done_x64
            .pr_io_x64:
                mov rax, wabi.WIN_EIO
            .pr_done_x64:
            end
            ret
        elseif_arch aarch64
            frame save x30, x19, x20, x21, x22, x23, locals(bmi: w32.BitmapInfoHeader), outargs 32, align 16
                mov x19, x0                             // csd
                mov x20, x1                             // surface
                mov x0, wabi.WIN_EINVAL
                cbz x19, .pr_done_a64
                cbz x20, .pr_done_a64
                ldr x21, [x19, Win32CsdState.procs]
                cbz x21, .pr_unsup_a64
                ldr x9, [x19, Win32CsdState.hwnd]
                cbz x9, .pr_closed_a64
                ldr x9, [x21, w32.Win32CsdProcs.get_dc]
                cbz x9, .pr_unsup_a64
                ldr x9, [x21, w32.Win32CsdProcs.set_di_bits_to_device]
                cbz x9, .pr_unsup_a64

                ldr w22, [x20, wabi.Surface.width]
                ldr w23, [x20, wabi.Surface.height]
                cbz w22, .pr_inval_a64
                cbz w23, .pr_inval_a64
                lsl w9, w22, 2
                ldr w10, [x20, wabi.Surface.stride_bytes]
                cmp w9, w10
                b.ne .pr_inval_a64
                ldr x9, [x20, wabi.Surface.pixels]
                cbz x9, .pr_inval_a64

                ldr x0, [x19, Win32CsdState.hwnd]
                ldr x9, [x21, w32.Win32CsdProcs.get_dc]
                blr x9                                  // advise:contract cb_w32_1
                cbz x0, .pr_io_a64
                mov x9, x0                              // hdc

                mov w10, w32.BitmapInfoHeader.SIZE
                str w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_size]
                str w22, [sp, frame.bmi + w32.BitmapInfoHeader.bi_width]
                neg w10, w23
                str w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_height]
                mov w10, 1
                strh w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_planes]
                mov w10, 32
                strh w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_bit_count]
                str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_compression]
                str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_size_image]
                str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_x_pels]
                str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_y_pels]
                str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_clr_used]
                str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_clr_important]

                // Save hdc in x22 (width already passed in w3!)
                mov x0, x9                              // arg0 = hdc
                mov w3, w22                             // arg3 = w
                mov x22, x9                             // save hdc in x22
                mov w1, 0                               // arg1 = xDest
                mov w2, 0                               // arg2 = yDest
                mov w4, w23                             // arg4 = h
                mov w5, 0                               // arg5 = xSrc
                mov w6, 0                               // arg6 = ySrc
                mov w7, 0                               // arg7 = startScan
                str x23, [sp, 0]                        // arg8 = cLines = h
                ldr x10, [x20, wabi.Surface.pixels]
                str x10, [sp, 8]                        // arg9 = lpvBits
                add x10, sp, frame.bmi
                str x10, [sp, 16]                       // arg10 = lpbmi
                str xzr, [sp, 24]                       // arg11 = DIB_RGB_COLORS (0)
                ldr x9, [x21, w32.Win32CsdProcs.set_di_bits_to_device]
                blr x9                                  // advise:contract cb_w32_4

                ldr x9, [x21, w32.Win32CsdProcs.release_dc]
                cbz x9, .pr_ok_a64
                ldr x0, [x19, Win32CsdState.hwnd]
                mov x1, x22
                blr x9                                  // advise:contract cb_w32_2
            .pr_ok_a64:
                mov x0, 0
                b .pr_done_a64
            .pr_inval_a64:
                mov x0, wabi.WIN_EINVAL
                b .pr_done_a64
            .pr_closed_a64:
                mov x0, wabi.WIN_ECLOSED
                b .pr_done_a64
            .pr_unsup_a64:
                mov x0, wabi.WIN_EUNSUPPORTED
                b .pr_done_a64
            .pr_io_a64:
                mov x0, wabi.WIN_EIO
            .pr_done_a64:
            end
            ret
end

// win32_csd_pump(arg0=Win32CsdState*, arg1=WinEventQueue*) -> ret0=WIN_OK / negative error
win32_csd_pump:
if_arch x86_64
    frame save rbx, rsi, rdi, r12, locals(msg: w32.Msg), outargs 48, align 16
                mov rbx, rcx
                mov rax, wabi.WIN_EINVAL
                test rbx, rbx
                jz .pmp_done_x64
                mov rdi, [rbx + Win32CsdState.procs]
                test rdi, rdi
                jz .pmp_unsup_x64
                cmp qword [rbx + Win32CsdState.hwnd], 0
                je .pmp_closed_x64
                cmp qword [rdi + w32.Win32CsdProcs.peek_message_a], 0
                je .pmp_unsup_x64
                mov r12d, 256                           // bounded messages per pump
            .pmp_lp_x64:
                lea rcx, [rsp + frame.msg]
                xor edx, edx
                xor r8d, r8d
                xor r9d, r9d
                mov qword [rsp + 32], w32.PM_REMOVE
                mov rax, [rdi + w32.Win32CsdProcs.peek_message_a]
                call rax                                // advise:contract cb_w32_4
                test eax, eax
                jz .pmp_ok_x64
                mov rax, [rdi + w32.Win32CsdProcs.translate_dispatch_msg]
                test rax, rax
                jz .pmp_nx_x64
                lea rcx, [rsp + frame.msg]
                call rax                                // advise:contract cb_w32_1
            .pmp_nx_x64:
                dec r12d
                jnz .pmp_lp_x64
            .pmp_ok_x64:
                xor eax, eax
                jmp .pmp_done_x64
            .pmp_closed_x64:
                mov rax, wabi.WIN_ECLOSED
                jmp .pmp_done_x64
            .pmp_unsup_x64:
                mov rax, wabi.WIN_EUNSUPPORTED
            .pmp_done_x64:
            end
            ret
        elseif_arch aarch64
            frame save x30, x19, x20, x21, locals(msg: w32.Msg), align 16
                mov x19, x0
                mov x0, wabi.WIN_EINVAL
                cbz x19, .pmp_done_a64
                ldr x20, [x19, Win32CsdState.procs]
                cbz x20, .pmp_unsup_a64
                ldr x9, [x19, Win32CsdState.hwnd]
                cbz x9, .pmp_closed_a64
                ldr x9, [x20, w32.Win32CsdProcs.peek_message_a]
                cbz x9, .pmp_unsup_a64
                mov w21, 256
            .pmp_lp_a64:
                add x0, sp, frame.msg
                mov x1, 0
                mov w2, 0
                mov w3, 0
                mov w4, w32.PM_REMOVE
                ldr x9, [x20, w32.Win32CsdProcs.peek_message_a]
                blr x9                                  // advise:contract cb_w32_4
                cbz w0, .pmp_ok_a64
                ldr x9, [x20, w32.Win32CsdProcs.translate_dispatch_msg]
                cbz x9, .pmp_nx_a64
                add x0, sp, frame.msg
                blr x9                                  // advise:contract cb_w32_1
            .pmp_nx_a64:
                subs w21, w21, 1
                b.ne .pmp_lp_a64
            .pmp_ok_a64:
                mov x0, 0
                b .pmp_done_a64
            .pmp_closed_a64:
                mov x0, wabi.WIN_ECLOSED
                b .pmp_done_a64
            .pmp_unsup_a64:
                mov x0, wabi.WIN_EUNSUPPORTED
            .pmp_done_a64:
            end
            ret
end

// win32_csd_close(arg0=Win32CsdState*) -> ret0=WIN_OK (idempotent)
win32_csd_close:
if_arch x86_64
    frame save rbx, outargs 32, align 16
                mov rbx, rcx
                test rbx, rbx
                jz .cl_ok_x64
                mov rcx, [rbx + Win32CsdState.hwnd]
                test rcx, rcx
                jz .cl_ok_x64
                mov qword [rbx + Win32CsdState.hwnd], 0
                mov dword [rbx + Win32CsdState.blur_active], 0
                mov rax, [rbx + Win32CsdState.procs]
                test rax, rax
                jz .cl_ok_x64
                mov rax, [rax + w32.Win32CsdProcs.destroy_window]
                test rax, rax
                jz .cl_ok_x64
                call rax                                // advise:contract cb_w32_1
            .cl_ok_x64:
                xor eax, eax
            end
            ret
        elseif_arch aarch64
            frame save x30, x19, align 16
                mov x19, x0
                cbz x19, .cl_ok_a64
                ldr x0, [x19, Win32CsdState.hwnd]
                cbz x0, .cl_ok_a64
                str xzr, [x19, Win32CsdState.hwnd]
                str wzr, [x19, Win32CsdState.blur_active]
                ldr x9, [x19, Win32CsdState.procs]
                cbz x9, .cl_ok_a64
                ldr x9, [x9, w32.Win32CsdProcs.destroy_window]
                cbz x9, .cl_ok_a64
                blr x9                                  // advise:contract cb_w32_1
            .cl_ok_a64:
                mov x0, 0
            end
            ret
end

end
end
