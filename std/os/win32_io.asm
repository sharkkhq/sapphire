// std/os/win32_io.asm — Layer 2: Composable Windows Console I/O, Files, Memory, Clock & Events (AArch64)
// Dependencies: Layer 0 (std/abi/win32.asm) only — zero USER32 or graphics-API deps.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wio.text
//   IAT    -> emit wio.iat
//   IDT    -> emit wio.idt
//   .rdata -> emit wio.rdata

if_arch aarch64

import "../abi/win32.asm" as w32

// Caller-owned console handle state (16 bytes)
struct WinConsole
    stdout_h: u64
    stderr_h: u64
end
assert WinConsole.SIZE == 16

// Caller-owned high-resolution QPC timer state (16 bytes)
struct WinClock
    freq:  u64
    start: u64
end
assert WinClock.SIZE == 16

region text, align=16

// con_init(x0 = WinConsole*)
align 4
con_init:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    mov x0, w32.STD_OUTPUT_HANDLE
    adrp x8, iat_GetStdHandle
    add x8, x8, iat_GetStdHandle & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, WinConsole.stdout_h]
    mov x0, w32.STD_ERROR_HANDLE
    adrp x8, iat_GetStdHandle
    add x8, x8, iat_GetStdHandle & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, WinConsole.stderr_h]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// con_write(x0 = WinConsole*, x1 = buf, x2 = len) -> x0 = bytes_written
align 4
con_write:
    stp x29, x30, [sp, -32]!
    ldr x0, [x0, WinConsole.stdout_h]
    str wzr, [sp, 16]
    add x3, sp, 16
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w0, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// con_puts(x0 = WinConsole*, x1 = cstr)
align 4
con_puts:
    mov x2, 0
.cp_len:
    ldrb w3, [x1, x2]
    cbz w3, .cp_go
    add x2, x2, 1
    b .cp_len
.cp_go:
    b con_write

// con_put_u64(x0 = WinConsole*, x1 = val)
align 4
con_put_u64:
    stp x29, x30, [sp, -64]!
    mov x29, sp
    add x3, sp, 56
    mov x4, x3
    mov x2, 10
    cbnz x1, .pu_lp
    mov w5, '0'
    strb w5, [x4, -1]!
    b .pu_wr
.pu_lp:
    cbz x1, .pu_wr
    udiv x5, x1, x2
    msub x6, x5, x2, x1
    add w6, w6, '0'
    strb w6, [x4, -1]!
    mov x1, x5
    b .pu_lp
.pu_wr:
    sub x2, x3, x4
    mov x1, x4
    bl con_write
    ldp x29, x30, [sp], 64
    ret

// con_put_i64(x0 = WinConsole*, x1 = val)
align 4
con_put_i64:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    tbz x20, 63, .pi_pos
    neg x20, x20
    adrp x1, s_wio_minus
    add x1, x1, s_wio_minus & 0xFFF
    mov x2, 1
    bl con_write
.pi_pos:
    mov x0, x19
    mov x1, x20
    bl con_put_u64
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// con_fail(x0 = WinConsole*, x1 = pfx_cstr, x2 = step_cstr, x3 = code_i64) [noreturn]
align 4
con_fail:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x2
    mov x21, x3
    bl con_puts
    mov x0, x19
    mov x1, x20
    bl con_puts
    mov x0, x19
    adrp x1, s_wio_rc
    add x1, x1, s_wio_rc & 0xFFF
    bl con_puts
    mov x0, x19
    mov x1, x21
    bl con_put_i64
    mov x0, x19
    adrp x1, s_wio_nl
    add x1, x1, s_wio_nl & 0xFFF
    bl con_puts
    mov w0, 1
    b exit_process

// file_write_two(x0 = path_cstr, x1 = hdr, x2 = hdr_len, x3 = body, x4 = body_len) -> x0 = ok (1/0)
align 4
file_write_two:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x1                 // hdr
    mov x20, x2                 // hdr_len
    mov x21, x3                 // body
    mov x22, x4                 // body_len

    mov w1, w32.GENERIC_WRITE
    mov w2, 0
    mov x3, 0
    mov w4, w32.CREATE_ALWAYS
    mov w5, w32.FILE_ATTRIBUTE_NORMAL
    mov x6, 0
    adrp x8, iat_CreateFileA
    add x8, x8, iat_CreateFileA & 0xFFF
    ldr x8, [x8]
    blr x8
    cmn x0, 1
    b.eq .fwt_fail
    mov x23, x0                 // handle

    cbz x20, .fwt_body
    mov x0, x23
    mov x1, x19
    mov x2, x20
    add x3, sp, 64
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8
.fwt_body:
    cbz x22, .fwt_close
    mov x0, x23
    mov x1, x21
    mov x2, x22
    add x3, sp, 64
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8
.fwt_close:
    mov x0, x23
    adrp x8, iat_CloseHandle
    add x8, x8, iat_CloseHandle & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x0, 1
    b .fwt_ret
.fwt_fail:
    mov x0, 0
.fwt_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// file_write_all(x0 = path_cstr, x1 = buf, x2 = len) -> x0 = ok (1/0)
align 4
file_write_all:
    mov x3, 0
    mov x4, 0
    b file_write_two

// file_read_all(x0 = path_cstr, x1 = dst_buf, x2 = max_len) -> x0 = bytes_read or -1
align 4
file_read_all:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x1
    mov x20, x2

    mov w1, w32.GENERIC_READ
    mov w2, w32.FILE_SHARE_READ
    mov x3, 0
    mov w4, w32.OPEN_EXISTING
    mov w5, w32.FILE_ATTRIBUTE_NORMAL
    mov x6, 0
    adrp x8, iat_CreateFileA
    add x8, x8, iat_CreateFileA & 0xFFF
    ldr x8, [x8]
    blr x8
    cmn x0, 1
    b.eq .fra_fail
    mov x21, x0

    str wzr, [sp, 48]
    mov x0, x21
    mov x1, x19
    mov x2, x20
    add x3, sp, 48
    mov x4, 0
    adrp x8, iat_ReadFile
    add x8, x8, iat_ReadFile & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x22, x0

    mov x0, x21
    adrp x8, iat_CloseHandle
    add x8, x8, iat_CloseHandle & 0xFFF
    ldr x8, [x8]
    blr x8
    cbz w22, .fra_fail
    ldr w0, [sp, 48]
    b .fra_ret
.fra_fail:
    mov x0, -1
.fra_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// vmem_alloc(x0 = bytes) -> x0 = ptr or 0
align 4
vmem_alloc:
    mov x1, x0
    mov x0, 0
    mov w2, w32.MEM_COMMIT | w32.MEM_RESERVE
    mov w3, w32.PAGE_READWRITE
    adrp x8, iat_VirtualAlloc
    add x8, x8, iat_VirtualAlloc & 0xFFF
    ldr x8, [x8]
    br x8

// vmem_free(x0 = ptr)
align 4
vmem_free:
    mov x1, 0
    mov w2, w32.MEM_RELEASE
    adrp x8, iat_VirtualFree
    add x8, x8, iat_VirtualFree & 0xFFF
    ldr x8, [x8]
    br x8

// clock_init(x0 = WinClock*)
align 4
clock_init:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    add x0, x19, WinClock.freq
    adrp x8, iat_QueryPerformanceFrequency
    add x8, x8, iat_QueryPerformanceFrequency & 0xFFF
    ldr x8, [x8]
    blr x8
    add x0, x19, WinClock.start
    adrp x8, iat_QueryPerformanceCounter
    add x8, x8, iat_QueryPerformanceCounter & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// clock_elapsed_f32(x0 = WinClock*) -> s0 = elapsed seconds
align 4
clock_elapsed_f32:
    stp x29, x30, [sp, -48]!
    str x19, [sp, 16]
    mov x19, x0
    add x0, sp, 32
    adrp x8, iat_QueryPerformanceCounter
    add x8, x8, iat_QueryPerformanceCounter & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x1, [sp, 32]
    ldr x2, [x19, WinClock.start]
    sub x1, x1, x2
    ldr x3, [x19, WinClock.freq]
    ucvtf d0, x1
    ucvtf d1, x3
    fdiv d0, d0, d1
    fcvt s0, d0
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// event_create() -> x0 = HANDLE
align 4
event_create:
    mov x0, 0
    mov w1, 0
    mov w2, 0
    mov x3, 0
    adrp x8, iat_CreateEventA
    add x8, x8, iat_CreateEventA & 0xFFF
    ldr x8, [x8]
    br x8

// event_wait(x0 = HANDLE, w1 = timeout_ms) -> w0 = wait result
align 4
event_wait:
    adrp x8, iat_WaitForSingleObject
    add x8, x8, iat_WaitForSingleObject & 0xFFF
    ldr x8, [x8]
    br x8

// get_cmdline() -> x0 = cstr
align 4
get_cmdline:
    adrp x8, iat_GetCommandLineA
    add x8, x8, iat_GetCommandLineA & 0xFFF
    ldr x8, [x8]
    br x8

// get_module_handle() -> x0 = HINSTANCE
align 4
get_module_handle:
    mov x0, 0
    adrp x8, iat_GetModuleHandleA
    add x8, x8, iat_GetModuleHandleA & 0xFFF
    ldr x8, [x8]
    br x8

// exit_process(w0 = exit_code) [noreturn]
align 4
exit_process:
    adrp x8, iat_ExitProcess
    add x8, x8, iat_ExitProcess & 0xFFF
    ldr x8, [x8]
    br x8

end

// ---- Composable PE32+ Import Regions for KERNEL32.dll ----
region iat, align=8
iat_k32_start:
iat_GetStdHandle:              qword hn_GetStdHandle
iat_WriteFile:                 qword hn_WriteFile
iat_ReadFile:                  qword hn_ReadFile
iat_ExitProcess:               qword hn_ExitProcess
iat_GetModuleHandleA:          qword hn_GetModuleHandleA
iat_GetCommandLineA:           qword hn_GetCommandLineA
iat_CreateEventA:              qword hn_CreateEventA
iat_WaitForSingleObject:       qword hn_WaitForSingleObject
iat_CreateFileA:               qword hn_CreateFileA
iat_CloseHandle:               qword hn_CloseHandle
iat_VirtualAlloc:              qword hn_VirtualAlloc
iat_VirtualFree:               qword hn_VirtualFree
iat_QueryPerformanceCounter:   qword hn_QueryPerformanceCounter
iat_QueryPerformanceFrequency: qword hn_QueryPerformanceFrequency
                               qword 0
end

region idt, align=4
    dword ilt_k32, 0, 0, dll_k32, iat_k32_start
end

region rdata, align=8
align 8
ilt_k32:
    qword hn_GetStdHandle, hn_WriteFile, hn_ReadFile, hn_ExitProcess
    qword hn_GetModuleHandleA, hn_GetCommandLineA, hn_CreateEventA
    qword hn_WaitForSingleObject, hn_CreateFileA, hn_CloseHandle
    qword hn_VirtualAlloc, hn_VirtualFree
    qword hn_QueryPerformanceCounter, hn_QueryPerformanceFrequency, 0

dll_k32:     byte "KERNEL32.dll", 0
s_wio_minus: byte "-", 0
s_wio_rc:    byte " rc=", 0
s_wio_nl:    byte "\n", 0

align 2
hn_GetStdHandle:              word 0
    byte "GetStdHandle", 0
align 2
hn_WriteFile:                 word 0
    byte "WriteFile", 0
align 2
hn_ReadFile:                  word 0
    byte "ReadFile", 0
align 2
hn_ExitProcess:               word 0
    byte "ExitProcess", 0
align 2
hn_GetModuleHandleA:          word 0
    byte "GetModuleHandleA", 0
align 2
hn_GetCommandLineA:           word 0
    byte "GetCommandLineA", 0
align 2
hn_CreateEventA:              word 0
    byte "CreateEventA", 0
align 2
hn_WaitForSingleObject:       word 0
    byte "WaitForSingleObject", 0
align 2
hn_CreateFileA:               word 0
    byte "CreateFileA", 0
align 2
hn_CloseHandle:               word 0
    byte "CloseHandle", 0
align 2
hn_VirtualAlloc:              word 0
    byte "VirtualAlloc", 0
align 2
hn_VirtualFree:               word 0
    byte "VirtualFree", 0
align 2
hn_QueryPerformanceCounter:   word 0
    byte "QueryPerformanceCounter", 0
align 2
hn_QueryPerformanceFrequency: word 0
    byte "QueryPerformanceFrequency", 0
end

end
